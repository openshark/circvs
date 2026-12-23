/// How each team theme's fans dress, seen from above. A fan faces -x, toward the track; the head is about 0.08 across.

const { PI, cos, sin } = Math;

const disc = (g, x, y, rx, style, ry = rx) => {
  g.beginPath();
  g.ellipse(x, y, rx, ry, 0, 0, 2 * PI);
  g.fillStyle = style;
  g.fill();
};
const strokes = (g, style, width, ...lines) => {
  g.beginPath();
  for (const [[x, y], ...rest] of lines) {
    g.moveTo(x, y);
    for (const p of rest) p.length === 4 ? g.quadraticCurveTo(...p) : g.lineTo(...p);
  }
  g.lineWidth = width;
  g.lineCap = "round";
  g.strokeStyle = style;
  g.stroke();
};
const fill = (g, style, ...points) => {
  g.beginPath();
  points.forEach((p, i) => g[i ? "lineTo" : "moveTo"](...p));
  g.fillStyle = style;
  g.fill();
};

/// Worn over the shoulders and hair, in the order listed.
const PIECES = {
  helm: (g, metal, shine = "#fff3cf") => { disc(g, -0.015, 0, 0.09, metal); disc(g, -0.04, -0.03, 0.025, shine); },
  crest: (g, style) => strokes(g, style, 0.055, [[-0.1, 0], [0.09, 0]]),
  plume: (g, style) => strokes(g, style, 0.05, [[0, 0], [0.1, 0.02, 0.17, 0.09]]),
  wreath: (g, style) => {
    g.beginPath(); g.arc(-0.015, 0, 0.078, 0.6, 2 * PI - 0.6);
    g.lineWidth = 0.04; g.strokeStyle = style; g.stroke();
  },
  band: (g, style) => strokes(g, style, 0.035, [[-0.03, -0.08], [-0.03, 0.08]]),
  brim: (g, style, crown, size = 0.13, ribbon = style) => { disc(g, 0.015, 0.012, size, "rgb(20 12 4 / 0.35)"); disc(g, -0.01, 0, size, style); disc(g, -0.01, 0, 0.078, ribbon); disc(g, -0.01, 0, 0.06, crown); },
  stetson: (g, style, crown) => { disc(g, -0.01, 0, 0.145, style, 0.1); disc(g, -0.01, 0, 0.075, crown, 0.055); },
  straw: (g, style, line) => {
    disc(g, -0.01, 0, 0.125, style);
    strokes(g, line, 0.012, ...[0, 1, 2, 3, 4, 5].map((i) => [[-0.01, 0], [-0.01 + 0.115 * cos(i * PI / 3), 0.115 * sin(i * PI / 3)]]));
    disc(g, -0.01, 0, 0.02, line);
  },
  point: (g, style) => { disc(g, -0.01, 0, 0.12, style); fill(g, "#6a5684", [0, -0.05], [0, 0.05], [0.17, 0.05]); },
  tricorne: (g, style, trim) => {
    fill(g, trim, [-0.16, 0], [0.1, -0.14], [0.1, 0.14]); fill(g, style, [-0.13, 0], [0.08, -0.11], [0.08, 0.11]);
  },
  horns: (g, style) => strokes(g, style, 0.04, [[0, -0.08], [-0.01, -0.17, -0.1, -0.17]], [[0, 0.08], [-0.01, 0.17, -0.1, 0.17]]),
  feathers: (g, ...styles) => [-1, -0.5, 0, 0.5, 1].forEach((a, i) =>
    strokes(g, styles[i % styles.length], 0.05, [[0.04 * cos(a), 0.05 * sin(a)], [0.21 * cos(a), 0.21 * sin(a)]])),
  fur: (g, style, crown) => { g.setLineDash([0.03, 0.045]); g.beginPath(); g.arc(-0.01, 0, 0.095, 0, 2 * PI); g.lineWidth = 0.06; g.lineCap = "round"; g.strokeStyle = style; g.stroke(); g.setLineDash([]); disc(g, -0.01, 0, 0.075, crown); },
  turban: (g, style, fold) => { disc(g, -0.01, 0, 0.105, style); strokes(g, fold, 0.018, [[-0.09, -0.03], [-0.01, 0.03, 0.08, -0.03]], [[-0.08, 0.04], [0, 0.08, 0.08, 0.03]]); },
  nemes: (g, style, stripe) => {
    fill(g, style, [-0.08, -0.07], [-0.08, 0.07], [0.09, 0.13], [0.09, -0.13]);
    strokes(g, stripe, 0.02, [[-0.05, -0.07], [-0.05, 0.07]], [[0, -0.09], [0, 0.09]], [[0.05, -0.11], [0.05, 0.11]]);
  },
  hair: (g, style) => { disc(g, 0.03, 0, 0.11, style, 0.085); disc(g, -0.01, 0, 0.08, style); },
  topknot: (g, style) => { disc(g, -0.01, 0, 0.078, style); disc(g, 0.03, 0, 0.032, "#0f0b08"); },
  hood: (g, style, face) => { disc(g, 0, 0, 0.095, style); disc(g, -0.065, 0, 0.035, face, 0.045); },
  ears: (g, fur, inner) => {
    for (const s of [-1, 1]) { fill(g, fur, [-0.05, s * 0.03], [0.05, s * 0.05], [0.03, s * 0.135]); disc(g, 0.01, s * 0.08, 0.018, inner); }
    disc(g, -0.015, 0, 0.082, fur);
  },
  spots: (g, style) => [[-0.04, -0.03], [0.01, 0.035], [0.03, -0.025], [-0.04, 0.035]].forEach(([x, y]) => disc(g, x, y, 0.014, style)),
  snout: (g, style) => { disc(g, -0.09, 0, 0.06, style, 0.045); for (const s of [-1, 1]) disc(g, -0.05, s * 0.04, 0.014, "#14120f"); },
  tail: (g, style) => strokes(g, style, 0.05, [[0.08, 0], [0.18, 0.01, 0.24, 0.09]]),
  fin: (g, style, dark) => { disc(g, -0.02, 0, 0.13, style, 0.075); fill(g, dark, [-0.05, 0], [0.09, -0.025], [0.09, 0.025]); fill(g, style, [0.09, 0], [0.19, -0.08], [0.15, 0], [0.19, 0.08]); },
  wings: (g, style, tip) => { for (const s of [-1, 1]) { fill(g, tip, [-0.05, s * 0.06], [0.03, s * 0.24], [0.13, s * 0.1]); fill(g, style, [-0.04, s * 0.05], [0.02, s * 0.18], [0.1, s * 0.07]); } },
  beak: (g, style) => fill(g, style, [-0.07, -0.03], [-0.07, 0.03], [-0.14, 0]),
  cape: (g, style, lining) => { fill(g, lining, [-0.04, -0.17], [0.2, -0.13], [0.15, 0], [0.2, 0.13], [-0.04, 0.17]); fill(g, style, [-0.01, -0.15], [0.18, -0.1], [0.13, 0], [0.18, 0.1], [-0.01, 0.15]); },
  visor: (g, style, peak) => { disc(g, -0.06, 0, 0.065, peak, 0.075); disc(g, 0, 0, 0.082, style); disc(g, -0.05, 0, 0.015, "#e8c55a"); },
  scarf: (g, style) => { disc(g, -0.01, 0, 0.085, style); strokes(g, style, 0.03, [[0.07, 0], [0.12, -0.035]], [[0.07, 0], [0.12, 0.035]]); },
  box: (g, metal, light) => {
    g.fillStyle = "#3d454c"; g.fillRect(-0.105, -0.095, 0.18, 0.19);
    g.fillStyle = metal; g.fillRect(-0.09, -0.08, 0.15, 0.16);
    for (const s of [-1, 1]) disc(g, -0.075, s * 0.035, 0.018, light);
    strokes(g, "#3d454c", 0.015, [[0.02, 0], [0.12, 0.05]]); disc(g, 0.12, 0.05, 0.02, "#e3241b");
  },
  alien: (g, style) => { disc(g, 0.01, 0, 0.115, style, 0.1); for (const s of [-1, 1]) disc(g, -0.06, s * 0.04, 0.03, "#0c1210", 0.022); },
  goggles: (g, style) => { for (const s of [-1, 1]) { disc(g, -0.07, s * 0.035, 0.03, "#d9d2bd"); disc(g, -0.07, s * 0.035, 0.02, style); } },
  spear: (g, style) => { strokes(g, "#5b3f25", 0.02, [[0.14, 0.19], [-0.14, 0.19]]); fill(g, style, [-0.13, 0.165], [-0.13, 0.215], [-0.2, 0.19]); },
  blade: (g, style) => { strokes(g, style, 0.028, [[-0.02, 0.19], [-0.22, 0.17]]); strokes(g, "#6b4a2c", 0.03, [[-0.02, 0.165], [-0.02, 0.215]]); },
};

const PALE = ["#e6ddd0", "#d9cfc4"], ROT = ["#8fa06a", "#76885a", "#a0a878"];

/// `wear`: outfits to share out, each a list of [piece, colours...]. `cloth`: for those not in the team's colour.
/// `head` is the one colour a head gets on the flat arenas, and `wide` marks a hat broader than the head.
export const FANS = {
  "olympians": { head: "#d9b548", cloth: ["#f3eee0", "#e4dcc8"], wear: [[["wreath", "#d9b548"]], [["wreath", "#6f8f45"]]] },
  "spartans": { head: "#b8452f", cloth: ["#8e2f22", "#a8764a"], wear: [[["helm", "#b98b3e"], ["crest", "#b3271e"]], [["helm", "#b98b3e"], ["crest", "#b3271e"], ["spear", "#d5d9dc"]]] },
  "persian-immortals": { head: "#d59b3a", cloth: ["#7c3f7a", "#c58a2e", "#2f7f86"], wear: [[["turban", "#e3c173", "#a8742a"]], [["turban", "#d98f35", "#8c4d1c"], ["spear", "#e2c25c"]]] },
  "pharaohs": { head: "#2f61a8", cloth: ["#f5f0e2", "#e9dfc6"], wear: [[["nemes", "#e2b93e", "#2456a0"]], [["hair", "#14110f"], ["band", "#e2b93e"]]] },
  "asgard": { head: "#a9b0b5", cloth: ["#6d5a43", "#54616b"], wear: [[["helm", "#9aa3a9"], ["horns", "#f0e6cc"]], [["hair", "#d9b45c"]], [["helm", "#9aa3a9"], ["horns", "#f0e6cc"], ["blade", "#d5d9dc"]]] },
  "britons-and-gauls": { head: "#b9562a", cloth: ["#4f6f4a", "#7a4a35", "#3f5f86"], wear: [[["hair", "#b9562a"]], [["hair", "#d8a94e"]], [["helm", "#a8854a"], ["plume", "#e9e2d0"]]] },
  "carthage": { head: "#7a4f95", cloth: ["#6f3f86", "#e8dcc0"], wear: [[["helm", "#c08e46"], ["plume", "#f0ead8"]], [["turban", "#6f3f86", "#4b2860"]]] },
  "furor-romanus": { head: "#5f8a3c", cloth: ["#f4f0e6", "#efe6d6", "#a32a2a"], wear: [[["wreath", "#5f8a3c"]], [["wreath", "#5f8a3c"]], [["helm", "#b0b5b8"], ["crest", "#a8231c"]]] },
  "beasts-of-myth": { head: "#5c8a6a", cloth: ["#4a7a6a", "#8a5a3a"], wear: [[["ears", "#8a6a44", "#d8b088"], ["horns", "#efe5cd"]], [["tail", "#3f7f5c"], ["ears", "#4c9068", "#d9c65a"], ["snout", "#5fa379"]]] },
  "warring-states": { head: "#dcbf7c", wide: true, cloth: ["#4d5a6b", "#7b3a34"], wear: [[["straw", "#dcbf7c", "#a5843f"]], [["topknot", "#17120f"]]] },
  "rising-sun": { head: "#cf2f2a", cloth: ["#33406b", "#efe8dc"], wear: [[["topknot", "#17120f"], ["band", "#f7f3ea"]], [["straw", "#e0c88c", "#ab8d4c"]], [["helm", "#33343a"], ["horns", "#e0b84a"]]] },
  "three-kingdoms": { head: "#c43a2c", cloth: ["#7c2f2a", "#34624f"], wear: [[["helm", "#8d9297"], ["plume", "#cf2f2a"]], [["scarf", "#e3c04a"]]] },
  "kurukshetra": { head: "#e58a2b", cloth: ["#e8b43c", "#c9455e", "#f3ead6"], wear: [[["turban", "#ee8f2d", "#b55c12"]], [["turban", "#d43d5c", "#8f2038"]], [["helm", "#dfb340"], ["plume", "#2f8f9b"]]] },
  "aztec-eagles": { head: "#2f9a78", wide: true, cloth: ["#f0e4c8", "#b5482f"], wear: [[["feathers", "#23a07a", "#d63b2d", "#23a07a", "#e9bd3d", "#23a07a"]], [["feathers", "#e9e1cc", "#7a4d2c"], ["beak", "#e2a92f"]]] },
  "sons-of-the-sun": { head: "#e0533a", cloth: ["#c23b3b", "#e39a2c", "#3a7fa0"], wear: [[["scarf", "#d8443a"], ["band", "#f0c23c"]], [["feathers", "#f0c23c", "#d8443a"]]] },
  "mongol-horde": { head: "#6b4a2e", cloth: ["#7d4a2a", "#3f5d7a"], wear: [[["fur", "#5d3f27", "#b5372c"]], [["fur", "#8a6a48", "#3c5f8a"], ["blade", "#d5d9dc"]]] },
  "wild-wild-west": { head: "#a87a48", wide: true, cloth: ["#a8653a", "#5f7690"], wear: [[["stetson", "#a87a48", "#86592f"]], [["stetson", "#d9c49a", "#b89d6c"]], [["stetson", "#4a3527", "#33241a"]]] },
  "the-armory": { head: "#b8c0c6", cloth: ["#7d868d", "#565d63"], wear: [[["helm", "#aeb7bd", "#fff"], ["blade", "#e6eaed"]], [["helm", "#8b949a", "#fff"], ["spear", "#e6eaed"]]] },
  "iron-beasts": { head: "#5f6a3c", cloth: ["#6a7144", "#8a8158"], wear: [[["helm", "#5f6a3c", "#8f9a66"], ["goggles", "#2b3a44"]], [["helm", "#6b5a3a", "#96845c"], ["goggles", "#2b3a44"]]] },
  "omerta": { head: "#23222a", wide: true, cloth: ["#2f3038", "#55565e"], wear: [[["brim", "#26262d", "#101014", 0.115, "#d8d2c4"]], [["brim", "#d9d0bd", "#b8ad96", 0.115, "#1b1b20"]]] },
  "buccaneers": { head: "#b8322a", cloth: ["#f0ead8", "#39506b"], wear: [[["tricorne", "#1e1c22", "#d9b04a"]], [["scarf", "#c2352c"]], [["scarf", "#c2352c"], ["blade", "#d5d9dc"]]] },
  "the-law": { head: "#22345c", cloth: ["#2b3f6b", "#3b4d78"], wear: [[["visor", "#22345c", "#0e1322"]], [["helm", "#1c2742", "#d9dde6"]]] },
  "dinosaurs": { head: "#6f9a3f", cloth: ["#6f8f45", "#8a7a3f"], wear: [[["tail", "#5c8a38"], ["ears", "#6f9a3f", "#c9d67a"], ["snout", "#86b04e"]], [["tail", "#a3743a"], ["ears", "#b0823f", "#e6c27a"], ["snout", "#c4964e"]]] },
  "sharks": { head: "#7f96a5", cloth: ["#6f8594", "#a9bac4"], wear: [[["fin", "#8299a8", "#4d6270"]], [["fin", "#9fb1bc", "#5f7583"]]] },
  "birds-of-prey": { head: "#f0ead8", wide: true, cloth: ["#7a5230", "#4f3a26"], wear: [[["wings", "#7a5230", "#3f2a18"], ["helm", "#f3eee0"], ["beak", "#eab02f"]], [["wings", "#98a0a6", "#4d5359"], ["helm", "#7d868c"], ["beak", "#eab02f"]]] },
  "big-cats": { head: "#e0a03c", cloth: ["#d99a3a", "#c9803a"], wear: [[["tail", "#dfa045"], ["ears", "#e5a944", "#3a2414"], ["spots", "#3a2414"]], [["tail", "#c9772e"], ["fur", "#9a5a24", "#dfa045"]], [["tail", "#26242a"], ["ears", "#2b2930", "#6a6570"]]] },
  "the-fangs": { head: "#17141a", skin: PALE, cloth: ["#2a2129", "#4a1822"], wear: [[["cape", "#1a161c", "#a3161f"], ["hair", "#121014"]], [["cape", "#1a161c", "#a3161f"], ["hair", "#d8d3cc"]]] },
  "werewolves": { head: "#7b746c", cloth: ["#6a5a48", "#57636b"], wear: [[["tail", "#6f675e"], ["ears", "#7f776d", "#3a322c"], ["snout", "#a39a8e"]], [["tail", "#4a3b30"], ["ears", "#574638", "#2a201a"], ["snout", "#7d6856"]]] },
  "the-coven": { head: "#1d1826", wide: true, cloth: ["#33283f", "#4a5a3a"], wear: [[["point", "#1d1826"]], [["point", "#2c2140"]], [["hood", "#33283f", "#9fbf7a"]]] },
  "zombies": { head: "#8fa06a", skin: ROT, cloth: ["#6f6a58", "#58604f"], wear: [[["helm", "#8fa06a", "#b9c48f"], ["spots", "#6b2a22"]], [["hair", "#4f4a3c"], ["spots", "#8fa06a"]]] },
  "clankers": { head: "#aab4bb", cloth: ["#8d979e", "#b0702f"], wear: [[["box", "#aab4bb", "#5fd4f0"]], [["box", "#c08a45", "#ffd25a"]]] },
  "aliens": { head: "#7fc04a", cloth: ["#8d97a8", "#5a5f86"], wear: [[["alien", "#86c84e"]], [["alien", "#a7b3ba"]]] },
};

export function dressUp(g, outfit) {
  for (const [piece, ...colours] of outfit) PIECES[piece](g, ...colours);
}
