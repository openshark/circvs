import { site } from "./site.js";

/// Fills `<span data-site="abandonAfter" data-unit="minute">5 minutes</span>` with the value in force, for pages that
/// quote a time an admin can change. `data-zero` is the text for 0; a bare number if there is no unit.
for (const el of document.querySelectorAll("[data-site]")) {
  let n = site[el.dataset.site], unit = el.dataset.unit;
  if (unit === "second" && n >= 120 && n % 60 === 0) { n /= 60; unit = "minute"; }
  el.textContent = n === 0 && el.dataset.zero ? el.dataset.zero : unit ? `${n} ${unit}${n === 1 ? "" : "s"}` : `${n}`;
}
