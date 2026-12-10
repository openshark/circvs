const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

let names = {};

/// Chariot name, else the owner's name when they own no other chariot, else the faction colour.
export function setChariotNames(chariots, players = {}) {
  const owned = {};
  for (const c of chariots) owned[c.owner] = (owned[c.owner] ?? 0) + 1;
  names = {};
  for (const c of chariots) {
    const name = c.stats?.name || (owned[c.owner] === 1 ? players[c.owner] : null);
    if (name) names[c.faction] = name;
  }
}

/// The faction swatch beside a name carries the colour.
export const who = (faction) => (names[faction] ? esc(names[faction]) : faction);

/// Unescaped, for text nodes such as SVG titles.
export const whoText = (faction) => names[faction] ?? faction;
