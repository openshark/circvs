import { api } from "./api.js";
import { buildLabel } from "./buildcode.js";

const select = document.getElementById("build");
const legend = document.getElementById("build-legend");
const rows = document.getElementById("rows");
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

async function load() {
  const build = select.value;
  legend.hidden = !build;
  legend.textContent = build ? buildLabel(build) : "";
  try {
    const board = await api.leaderboard(build);
    if (select.options.length === 1) {
      for (const code of board.builds) select.add(new Option(buildLabel(code), code));
    }
    rows.innerHTML = board.rows.length ? board.rows.map((r, i) => `<tr class="${r.you ? "you" : ""}">
      <td class="num">${i + 1}</td>
      <td class="who">${esc(r.name)}${r.bot ? ' <span class="bot-tag">bot</span>' : ""}</td>
      <td class="num">${r.races}</td><td class="num">${r.wins}</td><td class="num losses">${r.losses}</td>
      <td class="num">${Math.round(r.winRate * 100)}</td>
      <td class="num">${r.money == null ? "–" : r.money.toLocaleString()}</td></tr>`).join("")
      : '<tr><td colspan="7">No races yet.</td></tr>';
  } catch (e) {
    rows.innerHTML = `<tr><td colspan="7">${esc(e.message)}</td></tr>`;
  }
}

select.addEventListener("change", load);
load();
