/// TradingView's live gold widgets as Dar Dahab's TV screen embeds them
/// (`shops/dar_dahab/screen/index.html`): the ounce quote at the top and the
/// XAU/USD chart beside the prices.
///
/// On the web each one is put in the page itself, as Dar Dahab's screen does:
/// a `tradingview-widget-container` with TradingView's embed script inside it,
/// the settings as the script's text (`tv_view_web.dart`). An earlier build
/// ran the same script in an iframe's `srcdoc`, and there the widgets did not
/// show (owner, 2026-12-29).
library;

import 'dart:convert';
import 'dart:ui' show Color;

/// The symbol Dar Dahab's screen shows: gold in US dollars per ounce.
const tvGoldSymbol = 'TVC:GOLD';

const tvEmbedBase = 'https://s3.tradingview.com/external-embedding';

/// `#RRGGBB`.
String cssHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// `rgba(r,g,b,a)`.
String cssRgba(Color c, double a) => 'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},$a)';

/// One TradingView widget: which embed script, its settings, and the
/// container's own CSS (Dar Dahab's).
class TvEmbed {
  const TvEmbed({required this.widget, required this.config, this.containerStyle = '', this.widgetStyle = '', this.linkColor});

  /// `single-quote`, `advanced-chart`…
  final String widget;
  final Map<String, Object?> config;

  /// CSS of `.tradingview-widget-container` and of its `__widget` child.
  final String containerStyle, widgetStyle;

  /// The «by TradingView» line under the widget, in this colour; null = none.
  final String? linkColor;

  String get scriptSrc => '$tvEmbedBase/embed-widget-$widget.js';

  /// The settings as the script reads them (its text).
  String get configJson => jsonEncode(config);

  /// Changes whenever anything of the widget does (a new one is put in).
  String get id => '$widget|$containerStyle|$widgetStyle|$linkColor|$configJson';
}

/// The live ounce price (TradingView's single-quote widget), drawn 2.6× as
/// on Dar Dahab's screen.
TvEmbed tvQuote({required bool dark}) => TvEmbed(
      widget: 'single-quote',
      containerStyle: 'transform:scale(2.6);transform-origin:top left;width:38.4%;margin-top:6px;direction:ltr',
      config: {'symbol': tvGoldSymbol, 'width': '100%', 'isTransparent': true, 'colorTheme': dark ? 'dark' : 'light', 'locale': 'ar_AE'},
    );

/// The live chart (TradingView's advanced chart, 15 minutes a candle, no
/// toolbars), in the screen's colours and the shop's time zone.
TvEmbed tvChart({required bool dark, required Color background, required Color gold, required Color link, required String timezone}) => TvEmbed(
      widget: 'advanced-chart',
      containerStyle: 'height:100%;width:100%',
      widgetStyle: 'height:calc(100% - 32px);width:100%',
      linkColor: cssHex(link),
      config: {
        'autosize': true,
        'symbol': tvGoldSymbol,
        'interval': '15',
        'timezone': timezone,
        'theme': dark ? 'dark' : 'light',
        'style': '1',
        'locale': 'ar_AE',
        'hide_top_toolbar': true,
        'hide_side_toolbar': true,
        'allow_symbol_change': false,
        'save_image': false,
        'backgroundColor': cssHex(background),
        'gridColor': cssRgba(gold, dark ? .08 : .12),
        'support_host': 'https://www.tradingview.com',
      },
    );
