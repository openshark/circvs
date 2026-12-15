const COMMON = ["Marcus", "Lucius", "Gaius", "Titus", "Julia", "Livia", "Claudia", "Felix", "Victor", "Maximus", "Magnus", "Rufus",
  "Aurelia", "Antonia", "Octavia", "Flavius", "Cornelia", "Valeria", "Lupus", "Leo", "Aquila", "Aurora", "Fortuna", "Victoria",
  "Ferox", "Velox", "Celer", "Audax", "Draco", "Ventus", "Fulmen", "Sagitta", "Ignis", "Gladius", "Fortis"];
const UNCOMMON = ["Vopiscus", "Agrippina", "Opiter", "Spurius", "Appius", "Numerius", "Servius", "Mamercus", "Tanaquil", "Volumnia",
  "Galla Placidia", "Scaevola", "Corvinus", "Ahenobarbus", "Cunctator", "Poplicola", "Calpurnianus", "Diocles", "Scorpus", "Porphyrius",
  "Crescens", "Incitatus", "Procella", "Tonitrus", "Vulpes", "Quadrigarius", "Torquatus", "Cincinnatus", "Egeria", "Camilla"];
const STEMS = ["Velor", "Drav", "Calv", "Fulmin", "Tarqu", "Vorn", "Sabr", "Corv", "Lupin", "Quint", "Marv", "Octav", "Aurel", "Grav",
  "Festin", "Rapid", "Turbin", "Strid", "Pugn", "Cassiv"];
const ENDINGS = ["ius", "icus", "ianus", "ax", "ix", "inus", "ulus", "ella", "ina", "ia", "illa", "or"];
const EPITHETS = ["Velox", "Ferox", "Magnus", "Maximus", "Secundus", "Rotator", "Audax", "Celer", "Invictus", "Rufus", "Tardus", "Minor"];
const PIG = ["Julius Caesar", "Mark Antony", "Nero", "Brutus", "Cicero", "Spartacus", "Pompey", "Hadrian", "Trajan", "Caligula",
  "Chariot", "Fast Horse", "Big Wheels", "Whip Hand", "Last Lap", "Hot Hooves", "Circus Star", "Wild Ride", "Photo Finish", "Dust Cloud"];
const SPOONERS = ["Julius Caesar", "Marcus Brutus", "Gaius Marius", "Pompey Magnus", "Fabius Maximus", "Marcus Crassus",
  "Titus Livius", "Nero Claudius", "Tullius Cicero", "Scipio Barbatus", "Romulus Augustulus"];
const MANGLED = ["Julius Sneezer", "Mark Agony", "Nero Miss", "Brutus Force", "Marcus Oreolius", "Caligulater", "Augustus Wind",
  "Hadrian's Stall", "Spartacuss", "Trajan Horse", "Vespasian Scooter", "Scipio Afri-can't", "Tiberius Delirious", "Virgil Ante",
  "Ovid Achiever", "Pliny the Elbow", "Maximus Overdrive", "Constantine Worry", "Commodus Operandi", "Cato the Elderly",
  "Romulus Remiss", "Pompey Circumstance", "Cleopatrick", "Cassius Delay"];

const pick = (xs) => xs[Math.floor(Math.random() * xs.length)];
const capital = (w) => w[0].toUpperCase() + w.slice(1).toLowerCase();
const split = (w) => w.match(/^(qu|[^aeiou]*)(.*)$/i).slice(1);

export const pigLatin = (name) => name.split(" ").map((w) => {
  const [head, rest] = split(w);
  return capital(`${rest}${head || "w"}ay`);
}).join(" ");

export function spoonerism(name) {
  const [[a, restA], [b, restB]] = name.split(" ").map(split);
  return a && b ? `${capital(b + restA)} ${capital(a + restB)}` : `${capital(restB)} ${capital(a + restA)}`;
}

const KINDS = [
  [0.25, () => pick(COMMON)],
  [0.2, () => pick(UNCOMMON)],
  [0.35, () => pick(STEMS) + pick(ENDINGS) + (Math.random() < 0.35 ? ` ${pick(EPITHETS)}` : "")],
  [0.1, () => pigLatin(pick(PIG))],
  [0.1, () => Math.random() < 0.5 ? spoonerism(pick(SPOONERS)) : pick(MANGLED)],
];

/// A chariot or stable name of at most 24 characters (the server's limit), not among `taken`.
export function randomName(taken = []) {
  for (;;) {
    let r = Math.random();
    const [, make] = KINDS.find(([share]) => (r -= share) < 0) ?? KINDS[0];
    const name = make();
    if (name.length <= 24 && !taken.includes(name)) return name;
  }
}

export const withDie = (input) => `<span class="name-box">${input}<button type="button" data-random-name aria-label="Random name" title="Random name">🎲</button></span>`;

document.addEventListener("click", (e) => {
  const die = e.target.closest("[data-random-name]");
  if (!die) return;
  const input = die.previousElementSibling;
  input.value = randomName([...document.querySelectorAll(".name-box input")].map((i) => i.value));
  input.dispatchEvent(new Event("input", { bubbles: true }));
});
