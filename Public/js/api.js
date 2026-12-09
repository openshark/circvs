async function call(method, url, body) {
  const res = await fetch(url, {
    method,
    headers: body ? { "Content-Type": "application/json" } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.reason ?? `HTTP ${res.status}`);
  return data;
}

export const api = {
  track: (id) => call("GET", `/api/tracks/${id}`),
  race: () => call("GET", "/api/demo/race"),
  newRace: () => call("POST", "/api/demo/race"),
  orders: (speeds) => call("POST", "/api/demo/race/orders", { speeds }),
  begin: (strain, boost = false) => call("POST", "/api/demo/race/begin", { strain, boost }),
  attack: (defender, kind, target) => call("POST", "/api/demo/race/attack", { defender, kind, target }),
  defend: (defence, horse) => call("POST", "/api/demo/race/defend", { defence, horse }),
  preview: (path) => call("POST", "/api/demo/race/preview", { path }),
  route: (path, to) => call("POST", "/api/demo/race/route", { path, to }),
  commit: (path) => call("POST", "/api/demo/race/commit", { path }),
};
