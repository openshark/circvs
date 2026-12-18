const MOVED = {
  "controls": "/rules/controls",
  "reachability": "/rules/controls",
  "tablet": "/rules/controls",
  "phone": "/rules/controls",
  "undo": "/rules/controls",
  "timers": "/rules/controls",
  "results": "/rules/controls",
  "in-charge": "/rules/controls",
  "by-the-book": "/rules/controls",
  "combat": "/rules/combat",
  "combat-examples": "/rules/combat",
  "advanced": "/rules/advanced",
  "optional": "/rules/advanced",
  "figure8": "/rules/figure8",
  "figure8-bends": "/rules/figure8",
  "figure8-crossing": "/rules/figure8",
  "figure8-attacks": "/rules/figure8",
  "figure8-bolting": "/rules/figure8",
  "campaign": "/rules/seasons",
  "seasons": "/rules/seasons",
  "season-host": "/rules/seasons",
  "stables": "/rules/seasons",
  "purchases": "/rules/seasons",
  "betting": "/rules/seasons",
  "side-bets": "/rules/seasons",
  "skullduggery": "/rules/seasons",
  "loans": "/rules/seasons"
};

function follow() {
  const id = decodeURIComponent(location.hash.slice(1));
  if (Object.hasOwn(MOVED, id)) location.replace(`${MOVED[id]}#${id}`);
}
follow();
addEventListener("hashchange", follow);
