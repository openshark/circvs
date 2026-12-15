/// full → worn (half or more left) → bad → dead, for colour coding.
export function health(left, full) {
  if (left <= 0) return "dead";
  if (left >= full) return "full";
  return left / full >= 0.5 ? "worn" : "bad";
}
