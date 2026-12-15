import { lowMotion } from "./settings.js";

/// Zoom and pan by moving the board's viewBox; the track drawing itself never changes.
const MAX_ZOOM = 5;
const DRAG_START = 4;
/// Screen pixels per board square below which counter numbers are unreadable.
const READABLE = 15;
const GLIDE_MS = 600;
export const phone = matchMedia("(max-width: 700px)");

export function zoomable(svg, controls) {
  let full = null;
  let view = null;
  let gliding = 0;

  const apply = () => {
    svg.setAttribute("viewBox", view.join(" "));
    const zoomed = view[2] < full[2] - 1e-6;
    svg.classList.toggle("zoomed", zoomed);
    svg.style.setProperty("--marker-scale", String(Math.min(1.6, Math.max(0.7, 1.6 * view[2] / full[2]))));
    controls.querySelector("[data-zoom=reset]").disabled = !zoomed;
    fitNumbers();
  };
  const fitNumbers = () => svg.classList.toggle("no-factors", (svg.getScreenCTM()?.a ?? READABLE) < READABLE);
  new ResizeObserver(fitNumbers).observe(svg);

  const clamp = ([x, y, w, h]) => {
    w = Math.min(full[2], Math.max(full[2] / MAX_ZOOM, w));
    h = w * full[3] / full[2];
    x = Math.min(full[0] + full[2] - w, Math.max(full[0], x));
    y = Math.min(full[1] + full[3] - h, Math.max(full[1], y));
    return [x, y, w, h];
  };

  const toBoard = (clientX, clientY) => {
    const p = new DOMPoint(clientX, clientY).matrixTransform(svg.getScreenCTM().inverse());
    return [p.x, p.y];
  };

  const settle = () => cancelAnimationFrame(gliding);

  function glide(to) {
    settle();
    const from = view, began = performance.now();
    if (lowMotion() || document.hidden) { view = to; return apply(); }
    const step = (now) => {
      const t = Math.min(1, Math.max(0, (now - began) / GLIDE_MS));
      const k = t * t * (3 - 2 * t);
      view = from.map((v, i) => v + (to[i] - v) * k);
      apply();
      if (t < 1) gliding = requestAnimationFrame(step);
    };
    gliding = requestAnimationFrame(step);
  }

  function frame(ids, margin = 2) {
    const boxes = ids.map((id) => svg.querySelector(`.square[data-id="${id}"]`)?.getBBox()).filter(Boolean);
    if (!boxes.length) return;
    const left = Math.min(...boxes.map((b) => b.x)) - margin, right = Math.max(...boxes.map((b) => b.x + b.width)) + margin;
    const top = Math.min(...boxes.map((b) => b.y)) - margin, bottom = Math.max(...boxes.map((b) => b.y + b.height)) + margin;
    const w = Math.max(right - left, (bottom - top) * full[2] / full[3], full[2] / MAX_ZOOM);
    const h = w * full[3] / full[2];
    glide(clamp([(left + right - w) / 2, (top + bottom - h) / 2, w, h]));
  }

  function zoomAt(factor, [cx, cy] = [view[0] + view[2] / 2, view[1] + view[3] / 2]) {
    settle();
    const w = view[2] / factor;
    const h = w * full[3] / full[2];
    view = clamp([cx - (cx - view[0]) * (w / view[2]), cy - (cy - view[1]) * (h / view[3]), w, h]);
    apply();
  }

  function centreOn(x, y) {
    settle();
    view = clamp([x - view[2] / 2, y - view[3] / 2, view[2], view[3]]);
    apply();
  }

  function follow(factor = 2.5) {
    const mover = svg.querySelector(".chariot.active");
    if (!mover) return;
    if (view[2] >= full[2] - 1e-6) zoomAt(factor);
    const b = mover.getBBox();
    centreOn(b.x + b.width / 2, b.y + b.height / 2);
  }

  svg.addEventListener("wheel", (e) => {
    // Pinch on a trackpad arrives as ctrl+wheel; a plain wheel keeps scrolling the page.
    if (!full || !(e.ctrlKey || e.metaKey)) return;
    e.preventDefault();
    zoomAt(Math.exp(-e.deltaY * 0.01), toBoard(e.clientX, e.clientY));
  }, { passive: false });

  let drag = null;
  let dragged = false;
  let pinch = null;
  const touches = new Map();
  const zoomedIn = () => view[2] < full[2] - 1e-6;

  const startPinch = () => {
    const [a, b] = [...touches.values()];
    pinch = { dist: Math.hypot(a.x - b.x, a.y - b.y) || 1, w: view[2], at: toBoard((a.x + b.x) / 2, (a.y + b.y) / 2) };
    drag = null;
    dragged = true;
  };

  svg.addEventListener("pointerdown", (e) => {
    if (!full || e.button !== 0) return;
    settle();
    if (e.pointerType === "touch") {
      touches.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (touches.size === 2) return startPinch();
    }
    if (pinch) return;
    dragged = false;
    if (!zoomedIn()) return;
    drag = { x: e.clientX, y: e.clientY, view: [...view], scale: view[2] / svg.getBoundingClientRect().width };
  });
  window.addEventListener("pointermove", (e) => {
    if (touches.has(e.pointerId)) touches.set(e.pointerId, { x: e.clientX, y: e.clientY });
    if (pinch && touches.size === 2) {
      const [a, b] = [...touches.values()];
      const w = Math.min(full[2], Math.max(full[2] / MAX_ZOOM, pinch.w * pinch.dist / (Math.hypot(a.x - b.x, a.y - b.y) || 1)));
      // Keeps the board point first under the fingers' midpoint under it now.
      const [px, py] = toBoard((a.x + b.x) / 2, (a.y + b.y) / 2);
      const k = w / view[2];
      view = clamp([pinch.at[0] - (px - view[0]) * k, pinch.at[1] - (py - view[1]) * k, w, w * full[3] / full[2]]);
      apply();
      return;
    }
    if (!drag) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!dragged && Math.hypot(dx, dy) < DRAG_START) return;
    dragged = true;
    svg.classList.add("panning");
    view = clamp([drag.view[0] - dx * drag.scale, drag.view[1] - dy * drag.scale, drag.view[2], drag.view[3]]);
    apply();
  });
  const release = (e) => {
    touches.delete(e.pointerId);
    // The finger left after a pinch must not start a pan from where it was.
    if (touches.size < 2) pinch = null;
    drag = null;
    svg.classList.remove("panning");
  };
  window.addEventListener("pointerup", release);
  window.addEventListener("pointercancel", release);
  // A pan must not also count as a click on a square.
  svg.addEventListener("click", (e) => {
    if (!dragged) return;
    dragged = false;
    e.stopImmediatePropagation();
    e.preventDefault();
  }, true);

  controls.addEventListener("click", (e) => {
    const action = e.target.closest("[data-zoom]")?.dataset.zoom;
    if (!full || !action) return;
    if (action === "in") zoomAt(1.5);
    else if (action === "out") zoomAt(1 / 1.5);
    else if (action === "reset") { settle(); view = [...full]; apply(); }
    else if (action === "follow") follow(phone.matches ? 3 : 2.5);
  });

  document.addEventListener("keydown", (e) => {
    if (!full || e.target.closest?.("input, textarea, select") || e.metaKey || e.ctrlKey) return;
    if (e.key === "+" || e.key === "=") zoomAt(1.5);
    else if (e.key === "-") zoomAt(1 / 1.5);
    else if (e.key === "0") { settle(); view = [...full]; apply(); }
    else if (e.key === "f") follow();
  });

  return {
    follow,
    frame,
    fit: () => glide([...full]),
    /// Call after the track is drawn: its viewBox is the zoomed-out view.
    reset() {
      settle();
      full = svg.getAttribute("viewBox").split(" ").map(Number);
      controls.hidden = false;
      view = [...full];
      apply();
    },
  };
}
