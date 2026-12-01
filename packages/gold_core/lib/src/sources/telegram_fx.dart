/// Parser for the «الليرة الآن» Telegram currency post (port of
/// parseFxPost / pickFx from the prototype, covered by the same 7 tests).
library;

import '../parse_num.dart';
import '../prices.dart';

const fxPostTitle = 'نشرة أسعار صرف العملات مقابل الليرة السورية';

/// Outcome of parsing.
sealed class FxParse {
  const FxParse();
}

class FxOk extends FxParse {
  const FxOk(this.usd);
  final FxRate usd;
  @override
  bool operator ==(Object other) => other is FxOk && other.usd == usd;
  @override
  int get hashCode => usd.hashCode;
  @override
  String toString() => 'FxOk($usd)';
}

/// The post was a currency post but its format changed.
class FxFormatError extends FxParse {
  const FxFormatError();
  @override
  bool operator ==(Object other) => other is FxFormatError;
  @override
  int get hashCode => 1;
  @override
  String toString() => 'FxFormatError';
}

/// No currency post among the given posts.
class FxMissing extends FxParse {
  const FxMissing();
  @override
  bool operator ==(Object other) => other is FxMissing;
  @override
  int get hashCode => 2;
  @override
  String toString() => 'FxMissing';
}

double _toNumLoose(String x) =>
    double.tryParse(normDigits(x).replaceAll(RegExp('[,٬\\s]'), '').replaceFirst('٫', '.')) ??
    double.nan;

final _usdLine = RegExp(r'الدولار الأمريكي\s*[:：]\s*شراء\s*([\d.,٬]+)\s*\|\s*مبيع\s*([\d.,٬]+)');

/// Posts about gold or fuel prices are never read as an FX post.
final _offTopic = RegExp(r'ذهب|الذهب|غرام|عيار|محروقات|بنزين|مازوت|غاز|فيول');

/// One post → null (not a currency post) | [FxFormatError] | [FxOk].
///
/// A currency post is the bulletin ([fxPostTitle]) or any other post that has
/// the USD row («الدولار الأمريكي: شراء … | مبيع …») and is not about gold or
/// fuel. Only the USD row is read.
FxParse? parseFxPost(String text) {
  final t = normDigits(text);
  if (!t.contains(fxPostTitle)) {
    if (_offTopic.hasMatch(t)) return null;
    final m = _usdLine.firstMatch(t);
    if (m == null) return null;
    final buy = _toNumLoose(m.group(1)!), sell = _toNumLoose(m.group(2)!);
    return (buy > 0 && sell > 0) ? FxOk(FxRate(buy: buy, sell: sell)) : null;
  }
  final m = _usdLine.firstMatch(t);
  if (m == null) return const FxFormatError();
  final buy = _toNumLoose(m.group(1)!), sell = _toNumLoose(m.group(2)!);
  return (buy > 0 && sell > 0) ? FxOk(FxRate(buy: buy, sell: sell)) : const FxFormatError();
}

/// Posts newest → oldest; the first currency post wins; others are ignored.
FxParse pickFx(Iterable<String> posts) {
  for (final p in posts) {
    final r = parseFxPost(p);
    if (r != null) return r;
  }
  return const FxMissing();
}

/// Texts of the posts of a `t.me/s/<channel>` preview page, newest first.
List<String> telegramPreviewPosts(String html) {
  final re = RegExp(r'<div class="tgme_widget_message_text[^"]*"[^>]*>(.*?)</div>', dotAll: true);
  final posts = <String>[];
  for (final m in re.allMatches(html)) {
    var t = m.group(1)!.replaceAll(RegExp(r'<br\s*/?>'), '\n').replaceAll(RegExp(r'<[^>]+>'), '');
    t = t
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
    posts.add(t);
  }
  return posts.reversed.toList(); // page lists oldest → newest
}
