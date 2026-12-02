/// «وضع الخصوصية»: hides the shop's business numbers on screen.
///
/// The app switches [NumMask.on] (developer account while the owner did not
/// allow tech support to see the numbers); every display formatter of this
/// package ([f2], [f4], [fw], [fInt], [sg], [fmtL], [fmtOldL], [fCount],
/// [weightWords], [numWords] and everything built on them) then answers
/// [NumMask.text] instead of the digits. Off by default, so pure logic and
/// tests are unaffected. Code that formats a number to STORE it (notes, log
/// lines) wraps the call in [NumMask.raw].
library;

abstract final class NumMask {
  /// What a hidden number shows.
  static const text = '★★★';

  /// Hide business numbers now.
  static bool on = false;

  /// [text] while [on], else [shown].
  static String or(String Function() shown) => on ? text : shown();

  /// Runs [f] with the mask off (formatting a value that is stored, not shown).
  static T raw<T>(T Function() f) {
    final was = on;
    on = false;
    try {
      return f();
    } finally {
      on = was;
    }
  }
}
