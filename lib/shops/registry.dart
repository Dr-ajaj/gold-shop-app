import 'shop_screens.dart';

/// Screens of the shop this build is for (`--dart-define=SHOP=<id>`).
///
/// A customer with their own interface gets a folder `lib/shops/<id>/` (a Saudi
/// one: `lib/shops/saudi/<id>/`) and one line here, before the last one:
///
/// ```dart
/// if (Env.shop == 'some_shop') return const ShopScreens(home: SomeShopHome.new);
/// ```
///
/// `Env.shop` is a compile-time constant, so the app of one shop does not carry
/// the screens of another.
ShopScreens shopScreens() => ShopScreens.template;
