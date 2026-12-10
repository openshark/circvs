/// Sends unexpected browser errors to the server log. Rule refusals (4xx from the API) are not bugs and stay local.
let context = () => ({});
const sent = new Set();

export function reportContext(get) { context = get; }

export function report(err, kind = "error") {
  if (err?.status && err.status < 500) return;
  const message = String(err?.message ?? err);
  const stack = err?.stack ? String(err.stack) : undefined;
  const key = `${kind}|${message}|${stack?.split("\n")[1] ?? ""}`;
  if (sent.has(key)) return;
  sent.add(key);
  let extra = {};
  try { extra = context(); } catch {}
  fetch("/api/client-errors", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ message, kind, stack, page: location.pathname, userAgent: navigator.userAgent, ...extra }),
    keepalive: true,
  }).catch(() => {});
}

window.addEventListener("error", (e) => report(e.error ?? `${e.message} at ${e.filename}:${e.lineno}:${e.colno}`, "uncaught"));
window.addEventListener("unhandledrejection", (e) => report(e.reason, "unhandled rejection"));
