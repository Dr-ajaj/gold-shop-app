import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// The browser shows TradingView's widgets itself.
const tvLive = true;

/// [html] in an iframe of its own; a new page only when [html] changes.
Widget? tvView(String html) => HtmlElementView.fromTagName(
      key: ValueKey(html),
      tagName: 'iframe',
      onElementCreated: (Object e) {
        final f = e as web.HTMLIFrameElement;
        f.style
          ..border = '0'
          ..width = '100%'
          ..height = '100%'
          ..background = 'transparent';
        f.setAttribute('allowtransparency', 'true');
        f.setAttribute('scrolling', 'no');
        f.srcdoc = html.toJS;
      },
    );
