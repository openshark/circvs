// "Slot", not "promo" or "ad": blockers hide elements with those names.
/// A strip of fixed height, so what it carries can change without moving the lobby under it.
export const slotHTML = (name, { kind, label, href, more }) => `<aside class="lobby-slot" data-slot="${name}" data-kind="${kind}" aria-label="${label}">
  <p class="slot-label"><b>${label}</b> <span class="slot-meta"></span></p><p class="slot-text"></p><a class="slot-more" href="${href}">${more} ›</a></aside>`;

export function fillSlot(el, { meta, text }) {
  el.querySelector(".slot-meta").textContent = meta;
  el.querySelector(".slot-text").textContent = text;
}

/// The newest entry on the News page, which is the only place news is written.
export async function latestNews() {
  const res = await fetch("/news");
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const entry = new DOMParser().parseFromString(await res.text(), "text/html").querySelector(".release");
  return { meta: `${entry.id} · ${entry.querySelector("time").textContent}`, text: entry.querySelector(".teaser").textContent };
}
