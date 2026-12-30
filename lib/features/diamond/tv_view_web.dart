import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'tv_html.dart';

/// The browser shows TradingView's widgets itself.
const tvLive = true;

/// [w] put in the page as Dar Dahab's screen has it: the widget container,
/// TradingView's embed script inside it (run once the element is in the
/// page; Flutter keeps a platform view's element in the page's own DOM), and
/// the «by TradingView» line. A new element only when [w] changes.
Widget? tvView(TvEmbed w) => HtmlElementView.fromTagName(
      key: ValueKey(w.id),
      tagName: 'div',
      onElementCreated: (Object e) {
        final host = e as web.HTMLDivElement;
        host.style
          ..width = '100%'
          ..height = '100%'
          ..overflow = 'hidden'
          // Left to right as Dar Dahab's `.oz`: in the page's right-to-left
          // the ounce's box sat at the right and grew out past the frame
          // (owner, 2026-12-30).
          ..direction = 'ltr'
          ..background = 'transparent';
        final box = web.document.createElement('div') as web.HTMLDivElement
          ..className = 'tradingview-widget-container'
          ..setAttribute('style', w.containerStyle);
        final inner = web.document.createElement('div') as web.HTMLDivElement
          ..className = 'tradingview-widget-container__widget'
          ..setAttribute('style', w.widgetStyle);
        box.append(inner);
        if (w.linkColor case final color?) {
          final line = web.document.createElement('div') as web.HTMLDivElement
            ..className = 'tradingview-widget-copyright'
            ..setAttribute('style', 'font-size:13px;text-align:left;direction:ltr;padding:6px 10px;font-family:sans-serif');
          final a = web.document.createElement('a') as web.HTMLAnchorElement
            ..href = 'https://www.tradingview.com/'
            ..rel = 'noopener'
            ..target = '_blank'
            ..textContent = 'by TradingView'
            ..setAttribute('style', 'text-decoration:none;color:$color');
          line.append(a);
          box.append(line);
        }
        final s = web.document.createElement('script') as web.HTMLScriptElement
          ..src = w.scriptSrc
          ..async = true
          ..text = w.configJson;
        box.append(s);
        host.append(box);
      },
    );

/// TradingView's quote shows the live ounce on the web.
Future<double?> Function()? get liveOunceFetch => null;
