/// A TradingView page (`tv_html.dart`) as a widget: an iframe on the web;
/// null on Android and Windows, which have no web view in this app.
library;

export 'tv_view_io.dart' if (dart.library.js_interop) 'tv_view_web.dart';
