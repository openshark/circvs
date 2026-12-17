import { api } from "./api.js";
import "./problem.js";

api.version().then(({ version, build }) => {
  const running = document.getElementById("running-version");
  running.textContent = `The site is running v${version}, build ${build}.`;
  running.hidden = false;
}).catch(() => {});
