import { api } from "./api.js";

/// Left empty when the server can't be asked.
export const showVersion = (el) => api.version().then(({ version, build }) => {
  el.textContent = `v${version}`;
  el.title = `Build ${build}`;
}).catch(() => {});
