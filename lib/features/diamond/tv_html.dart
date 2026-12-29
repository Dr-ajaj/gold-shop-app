/// TradingView's live gold widgets as Dar Dahab's TV screen embeds them
/// (`shops/dar_dahab/screen/index.html`): the ounce quote at the top and the
/// XAU/USD chart beside the prices. Each is a whole small page, put in an
/// iframe's `srcdoc` on the web (`tv_view_web.dart`), so TradingView's own
/// embed script runs in a plain document, away from Flutter's DOM.
library;

import 'dart:convert';
import 'dart:ui' show Color;

/// The symbol Dar Dahab's screen shows: gold in US dollars per ounce.
const tvGoldSymbol = 'TVC:GOLD';

const _embed = 'https://s3.tradingview.com/external-embedding';

/// `#RRGGBB`.
String cssHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// `rgba(r,g,b,a)`.
String cssRgba(Color c, double a) => 'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},$a)';

String _page(String body) => '<!doctype html><html><head><meta charset="utf-8">'
    '<style>*{box-sizing:border-box;margin:0;padding:0}html,body{width:100%;height:100%;background:transparent;overflow:hidden}'
    '.tradingview-widget-copyright{font-size:13px;text-align:left;direction:ltr;padding:6px 10px;font-family:sans-serif}'
    '.tradingview-widget-copyright a{text-decoration:none}</style></head><body>$body</body></html>';

String _script(String widget, Map<String, Object?> cfg) =>
    // `<\/` keeps a `</script>` inside the settings from closing the tag.
    '<script src="$_embed/embed-widget-$widget.js" async>${jsonEncode(cfg).replaceAll('</', r'<\/')}</script>';

/// The live ounce price (TradingView's single-quote widget), drawn 2.6× as
/// on Dar Dahab's screen.
String tvQuoteHtml({required bool dark}) => _page(
      '<div class="tradingview-widget-container" style="transform:scale(2.6);transform-origin:top left;width:38.4%;margin-top:6px;direction:ltr">'
      '<div class="tradingview-widget-container__widget"></div>'
      '${_script('single-quote', {'symbol': tvGoldSymbol, 'width': '100%', 'isTransparent': true, 'colorTheme': dark ? 'dark' : 'light', 'locale': 'ar_AE'})}'
      '</div>',
    );

/// The live chart (TradingView's advanced chart, 15 minutes a candle, no
/// toolbars), in the screen's colours and the shop's time zone.
String tvChartHtml({required bool dark, required Color background, required Color gold, required Color link, required String timezone}) => _page(
      '<div class="tradingview-widget-container" style="height:100%;width:100%">'
      '<div class="tradingview-widget-container__widget" style="height:calc(100% - 32px);width:100%"></div>'
      '<div class="tradingview-widget-copyright"><a href="https://www.tradingview.com/" rel="noopener" target="_blank" style="color:${cssHex(link)}">by TradingView</a></div>'
      '${_script('advanced-chart', {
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
      })}'
      '</div>',
    );
