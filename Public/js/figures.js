import * as art from "./counters.js";

const lane = (id) => `<pattern id="sand-${id}" width="320" height="320" patternUnits="userSpaceOnUse">
  <image href="/img/arena-sand.webp" width="320" height="320"/><rect width="320" height="320" fill="var(--arena-lane-${id})"/></pattern>`;
document.body.insertAdjacentHTML("afterbegin", `<svg width="0" height="0" style="position:absolute" aria-hidden="true">${lane("a")}${lane("b")}</svg>`);

for (const g of document.querySelectorAll("[data-counter]")) {
  const faction = [...g.classList].find((c) => c.startsWith("faction-"))?.slice(8);
  const heading = Number(g.getAttribute("transform")?.match(/rotate\((-?[\d.]+)/)?.[1] ?? 0);
  const look = JSON.parse(g.dataset.look ?? "{}");
  g.innerHTML = { car: () => art.car(faction, look, heading), team: () => art.team(look, heading), carcass: art.carcass }[g.dataset.counter]();
}
