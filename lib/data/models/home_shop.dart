/// The kind of app this copy is (shop.json `country` and `base`).
///
/// Set once in `main()` before anything reads it. False on every copy without
/// `"country": "SA"` or `"base": "saudi"`, so shops made before it keep working
/// exactly as before.
abstract final class HomeShop {
  /// The Saudi base app (its sections, look and server): a shop made for Saudi
  /// Arabia, or a Syrian shop built on it (`"base": "saudi"`).
  static bool saudi = false;

  /// shop.json `country`: `SY` or `SA` ('' until `main()` sets it, read as
  /// Saudi). A Syrian shop on the Saudi base opens in the Syrian market
  /// ([Market.syria]).
  static String country = '';

  /// The market a never-chosen currency opens in.
  static bool get saudiByDefault => saudi && country != 'SY';
}

/// The market the app works in right now (REFERENCE §74): prices and their
/// sources, the shown currency, payment methods, units and wording.
///
/// * [syria]: everything as in Dar Dahab: Syrian sources (الليرة اليوم,
///   Telegram, the metals authority), the new Syrian pound, «سنتي», cash /
///   Sham Cash / card, the shop's own words.
/// * [saudi]: the Saudi app: the world gold price, riyals, «مليغرام», mada and
///   the Saudi methods, formal Saudi wording.
enum Market { syria, saudi }

/// [Market] of this moment, kept for code that has no `ref` (models, the
/// price service, the sync). Set by `DisplayCurrencyScope` from the chosen
/// currency; always [Market.syria] in an app that is not on the Saudi base.
abstract final class AppMarket {
  static Market current = Market.syria;
  static bool get saudi => current == Market.saudi;

  /// The market for a shown currency: on the Saudi base ([saudiApp]) the
  /// Syrian pound is the Syrian market and any other currency the Saudi one;
  /// off it, always Syria.
  static Market of({required bool saudiApp, required bool syrianPound}) => saudiApp && !syrianPound ? Market.saudi : Market.syria;

  /// A stored price of [source] belongs to the market of now: the world
  /// price to the Saudi market, the Syrian sources to the Syrian one (typed
  /// prices to both).
  static bool takes(String source) => saudi ? source != 'sp_today' && source != 'telegram' : source != 'world';
}
