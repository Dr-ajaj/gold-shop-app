/// The country this copy of the app was made for (shop.json `country`).
///
/// Set once in `main()` before anything reads it. False on every copy without
/// `"country": "SA"`, so shops made before it keep working exactly as before.
abstract final class HomeShop {
  static bool saudi = false;
}
