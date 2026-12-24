import { api } from "./api.js";

const FORM = "https://github.com/openshark/circvs/issues/new?template=bug_report.yml";

let where = () => ({});
let version = "";
api.version().then((v) => { version = `v${v.version} (${v.build})`; }).catch(() => {});

/// What the page is showing: `{ race, turn }`, asked for when a link is used.
export function problemContext(get) { where = get; }

const BROWSERS = [[/(?:Edg|EdgA|EdgiOS)\/(\d+)/, "Edge"], [/(?:Firefox|FxiOS)\/(\d+)/, "Firefox"], [/(?:Chrome|CriOS)\/(\d+)/, "Chrome"], [/Version\/(\d+).*Safari/, "Safari"]];
const SYSTEMS = [[/iPhone/, "iPhone"], [/iPad/, "iPad"], [/Android/, "Android"], [/Windows/, "Windows"], [/Mac OS X/, "Mac"], [/Linux/, "Linux"]];

/// Short on purpose: reports are public, and a full user agent identifies more than it helps.
export function browserName(ua) {
  const found = BROWSERS.map(([re, name]) => [ua.match(re)?.[1], name]).find(([v]) => v);
  const system = SYSTEMS.find(([re]) => re.test(ua))?.[1];
  return [found ? `${found[1]} ${found[0]}` : "Unknown browser", system].filter(Boolean).join(" on ");
}

function details() {
  const { race, turn } = where();
  return Object.entries({ race, turn, version, browser: `${browserName(navigator.userAgent)}, ${innerWidth}×${innerHeight}` })
    .filter(([, value]) => value != null && value !== "").map(([key, value]) => [key, String(value)]);
}

const formURL = () => `${FORM}&${new URLSearchParams(details())}`;
const mailURL = (href) => `${href.split("?")[0]}?subject=${encodeURIComponent("circvs problem")}&body=${encodeURIComponent(
  `What happened?\n\n\n\n${details().map(([key, value]) => `${key}: ${value}`).join("\n")}`)}`;

export const reportLink = (text = "Report a problem") => `<a href="${FORM}" target="_blank" rel="noopener" data-report="form">${text}</a>`;
export const otherWays = `<a href="/feedback#tell-us" target="_blank" rel="noopener">other ways</a>`;
export const knownIssues = `<a href="/feedback#known-issues" target="_blank" rel="noopener">Known issues</a>`;

/// Filled in as the link is used, so the turn is the one on screen.
function fill(e) {
  const link = e.target.closest?.("a[data-report]");
  if (link) link.href = link.dataset.report === "mail" ? mailURL(link.href) : formURL();
}
for (const type of ["click", "auxclick", "contextmenu"]) document.addEventListener(type, fill, true);
