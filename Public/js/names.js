const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

let names = {};
let owners = {};
let cars = {};

/// Chariot name, else the owner's name when they own no other chariot, else the faction colour.
export function setChariotNames(chariots, players = {}) {
  const owned = {};
  for (const c of chariots) owned[c.owner] = (owned[c.owner] ?? 0) + 1;
  names = {};
  owners = {};
  cars = {};
  for (const c of chariots) {
    cars[c.faction] = c.stats?.car.type;
    if (players[c.owner]) owners[c.faction] = players[c.owner];
    const name = c.stats?.name || (owned[c.owner] === 1 ? players[c.owner] : null);
    if (name) names[c.faction] = name;
  }
}

/// The faction swatch beside a name carries the colour.
export const who = (faction) => (names[faction] ? esc(names[faction]) : faction);

export const carType = (faction) => cars[faction];

/// Unescaped, for text nodes such as SVG titles.
export const whoText = (faction) => names[faction] ?? faction;

/// Names the player too when the label alone is only a colour.
export const whoOwner = (faction) => names[faction] || !owners[faction] ? who(faction) : `${faction} (${esc(owners[faction])})`;
