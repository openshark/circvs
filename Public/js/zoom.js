/// Zoom and pan by moving the board's viewBox; the track drawing itself never changes.
const MAX_ZOOM = 5;
const DRAG_START = 4;

export function zoomable(svg, controls) {
  let full = null;
  let view = null;

  const apply = () => {
    svg.setAttribute("viewBox", view.join(" "));
    const zoomed = view[2] < full[2] - 1e-6;
    svg.classList.toggle("zoomed", zoomed);
    svg.style.setProperty("--marker-scale", String(Math.min(1.6, Math.max(0.7, 1.6 * view[2] / full[2]))));
    controls.querySelector("[data-zoom=reset]").disabled = !zoomed;
  };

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

  function zoomAt(factor, [cx, cy] = [view[0] + view[2] / 2, view[1] + view[3] / 2]) {
    const w = view[2] / factor;
    const h = w * full[3] / full[2];
    view = clamp([cx - (cx - view[0]) * (w / view[2]), cy - (cy - view[1]) * (h / view[3]), w, h]);
    apply();
  }

  function centreOn(x, y) {
    view = clamp([x - view[2] / 2, y - view[3] / 2, view[2], view[3]]);
    apply();
  }

  function follow() {
    const mover = svg.querySelector(".chariot.active");
    if (!mover) return;
    if (view[2] >= full[2] - 1e-6) zoomAt(2.5);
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
  svg.addEventListener("pointerdown", (e) => {
    if (!full || view[2] >= full[2] - 1e-6 || e.button !== 0) return;
    drag = { x: e.clientX, y: e.clientY, view: [...view], scale: view[2] / svg.getBoundingClientRect().width };
    dragged = false;
  });
  window.addEventListener("pointermove", (e) => {
    if (!drag) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!dragged && Math.hypot(dx, dy) < DRAG_START) return;
    dragged = true;
    svg.classList.add("panning");
    view = clamp([drag.view[0] - dx * drag.scale, drag.view[1] - dy * drag.scale, drag.view[2], drag.view[3]]);
    apply();
  });
  window.addEventListener("pointerup", () => {
    drag = null;
    svg.classList.remove("panning");
  });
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
    else if (action === "reset") { view = [...full]; apply(); }
    else if (action === "follow") follow();
  });

  document.addEventListener("keydown", (e) => {
    if (!full || e.target.closest?.("input, textarea, select") || e.metaKey || e.ctrlKey) return;
    if (e.key === "+" || e.key === "=") zoomAt(1.5);
    else if (e.key === "-") zoomAt(1 / 1.5);
    else if (e.key === "0") { view = [...full]; apply(); }
    else if (e.key === "f") follow();
  });

  return {
    /// Call after the track is drawn: its viewBox is the zoomed-out view.
    reset() {
      full = svg.getAttribute("viewBox").split(" ").map(Number);
      controls.hidden = false;
      view = [...full];
      apply();
    },
  };
}
