/// «ل.س» small on the left of its number, as the home prices card shows it
/// (owner, 2026-12-30), wherever the Syrian lira is shown in the Saudi base
/// app. Dar Dahab (and every other shop app) keeps its own look untouched:
/// [liraLeftOn] is false there and every helper answers the plain text.
library;

import 'package:gold_core/gold_core.dart' show NumMask;
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;
import 'package:material_ui/material_ui.dart';

/// The size of «ل.س» next to its number (the home prices card: × .55).
const liraSymFactor = .55;

/// The Saudi base app.
bool get liraLeftOn => HomeShop.saudi;

/// «255,827 ل.س», «−1,200.5 ل.س جديدة», «★★★ ل.س»: the sign stays with the
/// number; «جديدة» / «قديمة» go with the symbol.
final _liraRe = RegExp('((?:[\u2212+-] ?)?(?:[0-9][0-9,.]*|${RegExp.escape(NumMask.text)}))[ \u00A0](ل\\.س(?: جديدة| قديمة)?)');

/// [sym] in its own right-to-left isolate: an Arabic letter before the
/// digits would make them Arabic numbers and swap the two. The number that
/// follows starts with a full-size space.
String liraSymIsolated(String sym) => '\u2067$sym\u2069';

/// True when [text] holds a lira amount [liraLeftSpans] would turn.
bool hasLira(String text) => liraLeftOn && _liraRe.hasMatch(text);

/// [text] with every «N ل.س» drawn as «ل.س N», the symbol small
/// ([liraSymFactor] of [size]) in [symColor], or null when off or when there
/// is no lira amount. Each amount sits in a left-to-right isolate (the
/// symbol in a right-to-left one), so the symbol is on the left in any
/// paragraph direction.
/// [always] skips the [liraLeftOn] check (the invoice looks of the Saudi
/// base, drawn without the app around them).
List<InlineSpan>? liraLeftSpans(String text, {required double size, required Color symColor, bool always = false}) {
  if (!always && !liraLeftOn) return null;
  final ms = _liraRe.allMatches(text).toList();
  if (ms.isEmpty) return null;
  final sym = TextStyle(fontSize: size * liraSymFactor, fontWeight: FontWeight.w500, color: symColor, fontFamily: AppFonts.body, letterSpacing: 0);
  final out = <InlineSpan>[];
  var at = 0;
  for (final m in ms) {
    if (m.start > at) out.add(TextSpan(text: text.substring(at, m.start)));
    out
      ..add(const TextSpan(text: '\u2066'))
      ..add(TextSpan(text: liraSymIsolated(m.group(2)!), style: sym))
      ..add(TextSpan(text: ' ${m.group(1)}'))
      ..add(const TextSpan(text: '\u2069'));
    at = m.end;
  }
  if (at < text.length) out.add(TextSpan(text: text.substring(at)));
  return out;
}

/// A [Text] that draws lira amounts as [liraLeftSpans]; exactly the plain
/// [Text] when there is none (Dar Dahab always).
class LiraText extends StatelessWidget {
  const LiraText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.textDirection,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.symColor,
    this.semanticsLabel,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  /// The symbol's colour (default: the label colour).
  final Color? symColor;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final plain = Text(text, style: style, textAlign: textAlign, textDirection: textDirection, maxLines: maxLines, overflow: overflow, softWrap: softWrap, semanticsLabel: semanticsLabel);
    if (!hasLira(text)) return plain;
    final size = DefaultTextStyle.of(context).style.merge(style).fontSize ?? 14;
    final spans = liraLeftSpans(text, size: size, symColor: symColor ?? context.shop.label);
    if (spans == null) return plain;
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      textAlign: textAlign,
      textDirection: textDirection,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      semanticsLabel: semanticsLabel ?? text,
    );
  }
}
