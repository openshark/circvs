/// Phone layout: one race panel at a time under the board. A tab whose panel changed while hidden gets a dot.
const PANES = { move: ".controls", results: ".live-info", log: ".race-log" };

export function initTabs(main, panel) {
  const tabs = main.querySelector("#tabs");
  const last = {};

  const select = (name) => {
    main.dataset.tab = name;
    for (const b of tabs.querySelectorAll("[data-tab]")) {
      const on = b.dataset.tab === name;
      b.setAttribute("aria-selected", String(on));
      if (on) b.classList.remove("fresh");
    }
  };

  tabs.addEventListener("click", (e) => {
    const name = e.target.closest("[data-tab]")?.dataset.tab;
    if (name) select(name);
  });

  new MutationObserver(() => {
    for (const [name, sel] of Object.entries(PANES)) {
      const html = panel.querySelector(sel)?.innerHTML ?? "";
      if (html !== last[name] && html && name !== main.dataset.tab) tabs.querySelector(`[data-tab=${name}]`).classList.add("fresh");
      last[name] = html;
    }
  }).observe(panel, { childList: true });
}
