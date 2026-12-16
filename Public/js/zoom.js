import { lowMotion } from "./settings.js";

/// Zoom and pan by moving the board's viewBox; the track drawing itself never changes.
const MAX_ZOOM = 5;
/// Phones zoom in until a square is this many pixels wide: a fingertip.
const FINGERTIP = 48;
/// Narrower than this and a square is hard to tap.
const TAPPABLE = 18;
const DRAG_START = 4;
const TOUCH_DRAG_START = 10;
const DOUBLE_TAP_MS = 300;
const DOUBLE_TAP_PX = 30;
/// Screen pixels per board square below which counter numbers are unreadable.
const READABLE = 15;
const GLIDE_MS = 600;
/// Phones: the zoom buttons cover this much of the board's foot, so the track can be pulled up clear of them.
const CONTROLS_PX = 54;
/// A phone either way up. Keep in step with the phone media queries in style.css.
export const phone = matchMedia("(max-width: 700px), (max-height: 500px) and (pointer: coarse)");

export function zoomable(svg, controls) {
  let full = null;
  let view = null;
  let gliding = 0;
  let painting = 0;
  let size = { w: 0, h: 0 };
  /// The player chose this view: nothing automatic may change its zoom until they press Fit.
  let held = false;
  const KEY = `circvs.view:${location.pathname}`;

  /// On a phone the view takes the board's own shape, so a zoomed-in track fills it.
  const aspect = () => (phone.matches && size.w && size.h ? size.h / size.w : full[3] / full[2]);
  const whole = () => {
    const w = Math.max(full[2], full[3] / aspect()), h = w * aspect();
    return [full[0] + (full[2] - w) / 2, full[1] + (full[3] - h) / 2, w, h];
  };
  const narrowest = () => (phone.matches && size.w ? Math.min(full[2] / MAX_ZOOM, size.w / FINGERTIP) : full[2] / MAX_ZOOM);
  const zoomedIn = () => view[2] < whole()[2] - 1e-6;

  const paint = () => {
    painting = 0;
    svg.setAttribute("viewBox", view.join(" "));
    const zoomed = zoomedIn();
    svg.classList.toggle("zoomed", zoomed);
    svg.style.setProperty("--marker-scale", String(Math.min(1.6, Math.max(0.7, 1.6 * view[2] / full[2]))));
    controls.querySelector("[data-zoom=reset]").disabled = !zoomed && !held;
    fitNumbers();
  };
  /// Fingers report moves faster than the screen redraws.
  const apply = () => { painting ||= requestAnimationFrame(paint); };
  const applyNow = () => { cancelAnimationFrame(painting); paint(); };

  const pixelsPerSquare = () => (size.w ? Math.min(size.w / view[2], size.h / view[3]) : READABLE);
  const fitNumbers = () => svg.classList.toggle("no-factors", pixelsPerSquare() < READABLE);

  const hold = (on = true) => {
    held = on;
    try {
      if (on) sessionStorage.setItem(KEY, JSON.stringify({ track: full, view }));
      else sessionStorage.removeItem(KEY);
    } catch { /* private browsing: the view just isn't kept */ }
  };

  /// A new size keeps the centre and the size of a square, so turning the phone never resets the view.
  const resized = () => {
    const { clientWidth: w, clientHeight: h } = svg;
    if (!w || !h || (w === size.w && h === size.h)) return;
    const before = size;
    const wasWhole = view && !zoomedIn();
    size = { w, h };
    if (!view) return;
    if (!phone.matches) {
      if (Math.abs(view[3] / view[2] - aspect()) < 1e-6) return fitNumbers();
    }
    settle();
    if (wasWhole || !before.w) view = wasWhole ? whole() : clamp(view);
    else {
      const vw = view[2] * w / before.w;
      view = clamp([view[0] + (view[2] - vw) / 2, view[1] + (view[3] - vw * aspect()) / 2, vw]);
    }
    applyNow();
  };
  new ResizeObserver(resized).observe(svg);
  phone.addEventListener("change", () => { size = { w: 0, h: 0 }; resized(); });

  /// A view longer than the track centres it instead of pinning an edge.
  const along = (at, length, from, span) => (length >= span ? from + (span - length) / 2 : Math.min(from + span - length, Math.max(from, at)));
  const foot = (w) => (phone.matches && size.w ? CONTROLS_PX * w / size.w : 0);

  const clamp = ([x, y, w]) => {
    const all = whole();
    w = Math.min(all[2], Math.max(narrowest(), w));
    const h = w * aspect();
    if (h < full[3]) return [along(x, w, full[0], full[2]), along(y, h, full[1], full[3] + foot(w)), w, h];
    return [along(x, w, full[0], full[2]), along(y, h, full[1], full[3]), w, h];
  };

  /// From `view` rather than the drawn matrix, which can be a frame behind.
  const toBoard = (clientX, clientY) => {
    const r = svg.getBoundingClientRect();
    const k = Math.min(r.width / view[2], r.height / view[3]);
    return [view[0] + view[2] / 2 + (clientX - r.left - r.width / 2) / k, view[1] + view[3] / 2 + (clientY - r.top - r.height / 2) / k];
  };

  const settle = () => { cancelAnimationFrame(gliding); gliding = 0; };
  const gesturing = () => touches.size > 0 || drag != null;

  function glide(to) {
    settle();
    const from = view, began = performance.now();
    if (lowMotion() || document.hidden) { view = to; return applyNow(); }
    const step = (now) => {
      const t = Math.min(1, Math.max(0, (now - began) / GLIDE_MS));
      const k = t * t * (3 - 2 * t);
      view = from.map((v, i) => v + (to[i] - v) * k);
      applyNow();
      gliding = t < 1 ? requestAnimationFrame(step) : 0;
    };
    gliding = requestAnimationFrame(step);
  }

  function boxOf(ids, margin) {
    const boxes = ids.map((id) => svg.querySelector(`.square[data-id="${id}"]`)?.getBBox()).filter(Boolean);
    if (!boxes.length) return null;
    return { left: Math.min(...boxes.map((b) => b.x)) - margin, right: Math.max(...boxes.map((b) => b.x + b.width)) + margin,
      top: Math.min(...boxes.map((b) => b.y)) - margin, bottom: Math.max(...boxes.map((b) => b.y + b.height)) + margin };
  }
  const widthFor = (b) => Math.max(b.right - b.left, (b.bottom - b.top) / aspect(), narrowest());

  /// Closes in on these squares. False when the view is the player's own: then it only pans, and only if the first square is out of sight.
  function frame(ids, margin = 2) {
    if (!view || gesturing()) return false;
    // The board may have only just appeared; measuring later would cut the glide short.
    resized();
    if (held) {
      keepInSight(ids[0]);
      return false;
    }
    // Too many squares for a fingertip each: keep the nearest ones.
    const widest = phone.matches ? Math.max(size.w / TAPPABLE, narrowest()) : Infinity;
    let b = boxOf(ids, margin);
    for (let n = ids.length - 1; b && n > 1 && widthFor(b) > widest; n -= 1) b = boxOf(ids.slice(0, n), margin);
    if (!b) return false;
    const w = widthFor(b), h = w * aspect();
    glide(clamp([(b.left + b.right - w) / 2, Math.max((b.top + b.bottom - h) / 2, b.bottom + foot(w) - h), w]));
    return true;
  }

  function keepInSight(id) {
    const b = boxOf([id], 1);
    if (!b) return;
    const [x, y, w, h] = view;
    if (b.left >= x && b.right <= x + w && b.top >= y && b.bottom <= y + h - foot(w)) return;
    glide(clamp([(b.left + b.right - w) / 2, (b.top + b.bottom - h) / 2, w]));
  }

  function zoomAt(factor, [cx, cy] = [view[0] + view[2] / 2, view[1] + view[3] / 2]) {
    settle();
    const w = Math.min(whole()[2], Math.max(narrowest(), view[2] / factor));
    const k = w / view[2];
    view = clamp([cx - (cx - view[0]) * k, cy - (cy - view[1]) * k, w]);
    apply();
  }

  function centreOn(x, y) {
    settle();
    view = clamp([x - view[2] / 2, y - view[3] / 2, view[2]]);
    apply();
  }

  function follow(factor = 2.5) {
    const mover = svg.querySelector(".chariot.active");
    if (!mover) return;
    if (!zoomedIn()) zoomAt(factor);
    const b = mover.getBBox();
    centreOn(b.x + b.width / 2, b.y + b.height / 2);
  }

  function fit() {
    hold(false);
    settle();
    view = whole();
    apply();
  }

  svg.addEventListener("wheel", (e) => {
    // Pinch on a trackpad arrives as ctrl+wheel; a plain wheel keeps scrolling the page.
    if (!full || !(e.ctrlKey || e.metaKey)) return;
    e.preventDefault();
    zoomAt(Math.exp(-e.deltaY * 0.01), toBoard(e.clientX, e.clientY));
    hold();
  }, { passive: false });

  let drag = null;
  let dragged = false;
  let pinch = null;
  let lastTap = null;
  const touches = new Map();

  const startPinch = () => {
    const [a, b] = [...touches.values()];
    pinch = { dist: Math.hypot(a.x - b.x, a.y - b.y) || 1, w: view[2], at: toBoard((a.x + b.x) / 2, (a.y + b.y) / 2) };
    drag = null;
    dragged = true;
  };
  const startDrag = (x, y) => { drag = { x, y, view: [...view], scale: 1 / Math.min(size.w / view[2] || 1, size.h / view[3] || 1) }; };

  svg.addEventListener("pointerdown", (e) => {
    if (!full || e.button !== 0) return;
    settle();
    if (e.pointerType === "touch") {
      // The first finger down means no other is: forget any whose release was never reported.
      if (e.isPrimary) { touches.clear(); pinch = null; }
      touches.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (touches.size === 2) return startPinch();
    }
    if (pinch) return;
    dragged = false;
    if (!zoomedIn()) return;
    startDrag(e.clientX, e.clientY);
  });
  window.addEventListener("pointermove", (e) => {
    if (touches.has(e.pointerId)) touches.set(e.pointerId, { x: e.clientX, y: e.clientY });
    if (pinch && touches.size === 2) {
      settle();
      const [a, b] = [...touches.values()];
      const w = Math.min(whole()[2], Math.max(narrowest(), pinch.w * pinch.dist / (Math.hypot(a.x - b.x, a.y - b.y) || 1)));
      // Keeps the board point first under the fingers' midpoint under it now.
      const [px, py] = toBoard((a.x + b.x) / 2, (a.y + b.y) / 2);
      const k = w / view[2];
      view = clamp([pinch.at[0] - (px - view[0]) * k, pinch.at[1] - (py - view[1]) * k, w]);
      apply();
      return;
    }
    if (!drag) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!dragged && Math.hypot(dx, dy) < (e.pointerType === "touch" ? TOUCH_DRAG_START : DRAG_START)) return;
    settle();
    dragged = true;
    svg.classList.add("panning");
    view = clamp([drag.view[0] - dx * drag.scale, drag.view[1] - dy * drag.scale, drag.view[2]]);
    apply();
  });
  const release = (e) => {
    const ours = touches.delete(e.pointerId) || drag;
    if (ours && dragged) hold();
    drag = null;
    svg.classList.remove("panning");
    // The finger left after a pinch carries on as a pan from where it is now.
    if (pinch && touches.size === 1) {
      const [rest] = touches.values();
      if (zoomedIn()) startDrag(rest.x, rest.y);
    }
    if (touches.size < 2) pinch = null;
  };
  window.addEventListener("pointerup", release);
  window.addEventListener("pointercancel", release);

  /// Two quick taps on the board show the whole track, or close in on that spot; not while squares are there to tap for a move.
  const doubleTapped = (e) => {
    const now = performance.now(), last = lastTap;
    lastTap = { at: now, x: e.clientX, y: e.clientY };
    if (e.pointerType !== "touch" || (svg.querySelector(".square.option, .square.path-head") && e.target.closest("[data-id], .chariot"))) return false;
    if (!last || now - last.at > DOUBLE_TAP_MS || Math.hypot(e.clientX - last.x, e.clientY - last.y) > DOUBLE_TAP_PX) return false;
    lastTap = null;
    return true;
  };
  svg.addEventListener("click", (e) => {
    if (dragged) {
      // A pan must not also count as a click on a square.
      dragged = false;
      e.stopImmediatePropagation();
      e.preventDefault();
    } else if (full && doubleTapped(e)) {
      e.stopImmediatePropagation();
      if (zoomedIn()) return fit();
      zoomAt(3, toBoard(e.clientX, e.clientY));
      hold();
    }
  }, true);

  // Safari zooms the page on a pinch whatever touch-action says, if one finger lands off the board.
  for (const type of ["gesturestart", "gesturechange"]) {
    document.addEventListener(type, (e) => { if (touches.size || e.target.closest?.("#board-wrap")) e.preventDefault(); }, { passive: false });
  }
  svg.addEventListener("touchmove", (e) => { if (phone.matches || e.touches.length > 1) e.preventDefault(); }, { passive: false });

  const act = {
    in: () => { zoomAt(1.5); hold(); },
    out: () => { zoomAt(1 / 1.5); hold(); },
    reset: fit,
    follow: () => { follow(phone.matches ? 3 : 2.5); hold(); },
  };
  controls.addEventListener("click", (e) => {
    const action = e.target.closest("[data-zoom]")?.dataset.zoom;
    if (full && action) act[action]();
  });

  document.addEventListener("keydown", (e) => {
    if (!full || e.target.closest?.("input, textarea, select") || e.metaKey || e.ctrlKey) return;
    if (e.key === "+" || e.key === "=") act.in();
    else if (e.key === "-") act.out();
    else if (e.key === "0") act.reset();
    else if (e.key === "f") act.follow();
  });

  return {
    frame,
    /// Back to the whole track by itself: not when the player chose the view.
    fit: () => { if (view && !held && !gesturing()) { resized(); glide(whole()); } },
    /// Call after the track is drawn: its viewBox is the zoomed-out view.
    reset() {
      settle();
      full = svg.getAttribute("viewBox").split(" ").map(Number);
      size = { w: svg.clientWidth, h: svg.clientHeight };
      controls.hidden = false;
      view = whole();
      held = false;
      // Phones drop a page in the background and load it again.
      try {
        const kept = JSON.parse(sessionStorage.getItem(KEY));
        if (kept && String(kept.track) === String(full)) { view = size.w ? clamp(kept.view) : kept.view; held = true; }
      } catch { /* nothing kept */ }
      applyNow();
    },
  };
}
