/// Helpers that reproduce JavaScript number semantics exactly.
library;

/// JS `Math.round`: rounds half toward +infinity.
double jsRound(double x) {
  if (!x.isFinite) return x;
  final f = x.floorToDouble();
  return (x - f >= 0.5) ? f + 1 : f;
}

/// JS `Math.floor` for finite numbers, returned as int.
int jsFloorInt(num x) => x.floor();

/// JS `isFinite(x)` for a value that may be null.
bool jsIsFinite(num? x) => x != null && x.isFinite;
