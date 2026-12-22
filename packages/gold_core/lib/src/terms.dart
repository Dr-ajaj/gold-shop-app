/// Wording of the app. Every shop keeps its own words; the Saudi copy (today
/// only «حساب العرض») shows formal Arabic with the terms of the Saudi gold
/// market instead (عميل، جرام، مليغرام، يناير…). REFERENCE §37.
library;

abstract final class Terms {
  /// True while the Saudi wording is on. Off = every shop's texts, untouched.
  static bool saudi = false;
}

/// [shop] as always, or [saudi] while the Saudi wording is on. Read it when a
/// widget builds, never from a `static final` / top-level `final`.
String tx(String shop, String saudi) => Terms.saudi ? saudi : shop;
