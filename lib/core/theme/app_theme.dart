import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:gold_core/gold_core.dart' show Terms;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;

import 'slide_transitions.dart';

/// Font families bundled in assets/fonts (see pubspec.yaml).
abstract final class AppFonts {
  /// Body text (Arabic UI).
  static const body = 'IBM Plex Sans Arabic';

  /// The browser: plain text there has no phone font to use, so it was drawn
  /// with a wider one fetched from the internet while opening.
  static bool browser = kIsWeb;

  /// Plain text: the phone's own font in an installed app (as always), the
  /// bundled one in the Saudi web app (whichever market it is in).
  static String? get plain => browser && (Terms.saudi || HomeShop.saudi) ? body : null;

  /// Headings (`--fh`).
  static const heading = 'Noto Naskh Arabic';

  /// Numbers (`--fn`): Montserrat with Arabic fallback.
  static const numbers = 'Montserrat';

  /// Last fallback of the number font for symbols the bundled fonts lack
  /// (the ★ of «وضع الخصوصية»). Not bundled: phones / Windows draw ★ with
  /// their system symbol font anyway; the preview screenshots register
  /// DejaVu Sans under this name.
  static const symbols = 'DejaVu Sans';
}

/// Shop colours available anywhere via `Theme.of(context).extension<ShopTokens>()!`.
@immutable
class ShopTokens extends ThemeExtension<ShopTokens> {
  const ShopTokens(this.c);
  final ShopColors c;

  @override
  ShopTokens copyWith({ShopColors? c}) => ShopTokens(c ?? this.c);

  @override
  ShopTokens lerp(ShopTokens? other, double t) =>
      other == null || identical(other.c, c) ? this : ShopTokens(t <= 0 ? c : t >= 1 ? other.c : ShopColors.lerp(c, other.c, t));
}

extension ShopTokensX on BuildContext {
  ShopColors get shop => Theme.of(this).extension<ShopTokens>()!.c;
}

/// Number style: Montserrat, LTR digits.
TextStyle numberStyle(ShopColors c, {double size = 18, FontWeight weight = FontWeight.w700}) => TextStyle(
  fontFamily: AppFonts.numbers,
  fontFamilyFallback: const [AppFonts.body, AppFonts.symbols],
  fontSize: size,
  fontWeight: weight,
  color: c.value,
);

ThemeData buildTheme(ShopColors c) {
  final scheme = ColorScheme(
    brightness: c.dark ? Brightness.dark : Brightness.light,
    primary: c.primary,
    onPrimary: c.onPrimary,
    secondary: c.primaryPress,
    onSecondary: c.text,
    error: c.danger,
    onError: Colors.white,
    surface: c.card,
    onSurface: c.text,
    surfaceContainerHighest: c.soft,
    outline: c.line,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: c.dark ? _night(scheme, c) : scheme,
    fontFamily: AppFonts.body,
    scaffoldBackgroundColor: c.bg,
    splashFactory: NoSplash.splashFactory,
    pageTransitionsTheme: slidePageTransitionsTheme,
  );
  final heading = TextStyle(fontFamily: AppFonts.heading, color: c.value, fontWeight: FontWeight.w700);
  final t = base.copyWith(
    extensions: [ShopTokens(c)],
    textTheme: base.textTheme
        .apply(bodyColor: c.text, displayColor: c.value)
        .copyWith(
          headlineLarge: heading.copyWith(fontSize: 30, height: 1.3),
          headlineMedium: heading.copyWith(fontSize: 24, height: 1.3),
          titleMedium: heading.copyWith(fontSize: 17, color: c.label),
          bodyMedium: TextStyle(fontFamily: AppFonts.plain, fontSize: 16, height: 1.5, color: c.text),
          bodySmall: TextStyle(fontFamily: AppFonts.plain, fontSize: 13, color: c.label),
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.value,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: heading.copyWith(fontSize: 22),
    ),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.line, width: .5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w700, fontSize: 16),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: c.card,
        foregroundColor: c.value,
        minimumSize: const Size(0, 48),
        side: BorderSide(color: c.line, width: .5),
        shape: const StadiumBorder(),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      labelStyle: TextStyle(fontFamily: AppFonts.plain, color: c.label, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.line, width: .5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.line, width: .5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.value, width: 1.5),
      ),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: .5, space: 1),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.text,
      // Dark words on the light bar at night.
      contentTextStyle: TextStyle(fontFamily: AppFonts.body, color: c.dark ? c.bg : Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
    ),
  );
  if (!c.dark) return t;
  // The night palette («الثيم» داكن): the day look above stays as it was; the
  // parts Material draws by itself get the dark cards and readable words.
  return t.copyWith(
    dialogTheme: DialogThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: heading.copyWith(fontSize: 18),
      contentTextStyle: TextStyle(fontFamily: AppFonts.plain, fontSize: 15, height: 1.5, color: c.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.card, surfaceTintColor: Colors.transparent, modalBackgroundColor: c.card),
    popupMenuTheme: PopupMenuThemeData(color: c.card, surfaceTintColor: Colors.transparent, textStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 14, color: c.text)),
    chipTheme: ChipThemeData(
      backgroundColor: c.card,
      selectedColor: c.ink,
      side: BorderSide(color: c.line, width: .5),
      labelStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 13, color: c.value),
      secondaryLabelStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 13, color: c.onInk),
      checkmarkColor: c.onInk,
      shape: const StadiumBorder(),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: c.dark ? c.primary : c.value)),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary, linearTrackColor: c.soft, circularTrackColor: c.soft),
    iconTheme: IconThemeData(color: c.value),
    listTileTheme: ListTileThemeData(textColor: c.text, iconColor: c.value),
    datePickerTheme: DatePickerThemeData(backgroundColor: c.card, surfaceTintColor: Colors.transparent, headerBackgroundColor: c.ink, headerForegroundColor: c.onInk),
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.dark ? c.primary : c.value, selectionColor: c.primary.withValues(alpha: .35), selectionHandleColor: c.primary),
  );
}

ColorScheme _night(ColorScheme s, ShopColors c) => s.copyWith(
    // Menus, pickers and the date dialog draw on these.
    surfaceContainerLowest: c.card,
    surfaceContainerLow: c.card,
    surfaceContainer: c.card,
    surfaceContainerHigh: c.card,
    onSurfaceVariant: c.label,
    primaryContainer: c.soft,
    onPrimaryContainer: c.value,
    secondaryContainer: c.soft,
    onSecondaryContainer: c.value,
    surfaceTint: Colors.transparent,
);
