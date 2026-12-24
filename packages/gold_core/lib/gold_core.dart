/// Pure Dart core of the gold-shop accounts app.
///
/// Every formula here is a line-by-line port of the owner's original page
/// (`==CORE==` block of dar-dahab-v-abdulrahman.html). Arithmetic is IEEE-754
/// double exactly like the JS original, so every value formatted with
/// [f2] / [f4] matches the page digit for digit. Weights are summed as integer
/// centi-grams ([sumWeights]) exactly like the original.
library;

export 'src/js_num.dart';
export 'src/parse_num.dart';
export 'src/terms.dart';
export 'src/words.dart';
export 'src/calc.dart';
export 'src/purchases.dart';
export 'src/format.dart';
export 'src/num_mask.dart';
export 'src/payments.dart';
export 'src/prices.dart';
export 'src/sources/telegram_fx.dart';
export 'src/sources/sp_today.dart';
export 'src/sources/sp_today_fx.dart';
export 'src/sources/world_gold.dart';
