/// How a team speed adds up, in a tip beside the number: hover shows it, a click or tap keeps it open.
/// The browser's own tooltip was too slow to find, and never came on a touch screen.
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

/// `key` names the number on the page, so the tip can follow it through a redraw.
export const speedDetail = (key, text, { speed, max, lines }, cls = "") =>
  `<button type="button" class="calc ${cls}" data-calc="${esc(key)}" data-lines="${esc(JSON.stringify(lines))}" aria-expanded="false" aria-label="Team speed ${speed}, maximum Turn Speed ${max}: how it adds up">${text}</button>`;

let tip = null;
let at = null;
let pinned = false;

function close() {
  if (!at) return;
  at.setAttribute("aria-expanded", "false");
  at = null;
  pinned = false;
  tip.hidden = true;
  redraws.disconnect();
}

function place() {
  const r = at.getBoundingClientRect();
  const { offsetWidth: w, offsetHeight: h } = tip;
  tip.style.left = `${Math.max(4, Math.min(r.left + r.width / 2 - w / 2, innerWidth - w - 4))}px`;
  tip.style.top = `${r.top - h - 6 >= 4 ? r.top - h - 6 : Math.max(4, Math.min(r.bottom + 6, innerHeight - h - 4))}px`;
}

function open(button, pin) {
  if (at && at !== button) close();
  if (!tip) {
    tip = Object.assign(document.createElement("div"), { id: "speed-tip", hidden: true });
    tip.setAttribute("role", "status");
    document.body.append(tip);
  }
  at = button;
  pinned = pin;
  at.setAttribute("aria-expanded", "true");
  const html = `<dl>${JSON.parse(at.dataset.lines).map(([k, v, cls]) => `<dt class="${cls ?? ""}">${esc(k)}</dt><dd class="${cls ?? ""}">${esc(v)}</dd>`).join("")}</dl>`;
  tip.hidden = false;
  if (tip.innerHTML !== html) tip.innerHTML = html;
  place();
  redraws.observe(document.body, { childList: true, subtree: true });
}

/// The race redraws its tables whole: move to the new copy of the number, or close if it has gone.
const redraws = new MutationObserver(() => {
  if (!at || at.isConnected) return;
  const again = [...document.querySelectorAll("[data-calc]")].find((b) => b.dataset.calc === at.dataset.calc && b.offsetParent);
  again ? open(again, pinned) : close();
});

const calcAt = (e) => e.target.closest?.("[data-calc]");
document.addEventListener("pointerover", (e) => {
  if (e.pointerType === "touch" || pinned) return;
  const button = calcAt(e);
  button ? open(button, false) : close();
});
document.addEventListener("click", (e) => {
  const button = calcAt(e);
  if (button) button === at && pinned ? close() : open(button, true);
  else if (!e.target.closest?.("#speed-tip")) close();
});
// Race shortcuts listen on the document: Enter or Space on the number only opens it, and Escape closes just the tip.
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && at) { close(); e.stopPropagation(); }
  else if (["Enter", " "].includes(e.key) && calcAt(e)) e.stopPropagation();
}, true);
document.addEventListener("scroll", (e) => { if (e.target !== tip) close(); }, true);
addEventListener("resize", close);
