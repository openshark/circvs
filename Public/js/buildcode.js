/// Readable labels for team build codes (docs/build-codes.md).
const CARS = ["Light", "Normal", "Heavy"];
const WHIPS = ["no whip", "whip", "long whip"];
const BLADES = ["none", "blades", "long blades"];
const DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz";

export function buildLabel(code) {
  if (/^b[0-2]{4}$/.test(code)) {
    const [d, c, s, e] = [...code.slice(1)].map(Number);
    return `${code} · Driver ${d} · ${CARS[c]} car · Speed ${s} · Endurance ${e}`;
  }
  if (/^s1[0-9a-z]{13}$/.test(code)) {
    const n = [...code.slice(2)].map((ch) => DIGITS.indexOf(ch));
    const weapons = ["dust", "knife", "spear"].filter((_, i) => n[12] & (1 << i));
    return `${code} · Horses ${n.slice(0, 4).join("-")} · Driver ${n[4]} · Hits ${n[5] * 2} · ${WHIPS[n[6]]} · Wheels ${n[7] * 2}/${n[8] * 2}`
      + ` · Endurance ${20 + n[9] * 5} · Blades ${BLADES[n[10]]}/${BLADES[n[11]]}` + (weapons.length ? ` · ${weapons.join(", ")}` : "");
  }
  return code;
}
