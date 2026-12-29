import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:gold_core/gold_core.dart' show WorldGoldParser;
import 'package:gold_shop_app/data/prices/live_prices_service.dart' show httpFetch;

import 'tv_html.dart';

/// No web view here: the screen keeps its layout without the live widgets.
const tvLive = false;

Widget? tvView(TvEmbed w) => null;

/// Where TradingView's quote cannot be (Android, Windows), the screen asks
/// the world spot price (the same source the Saudi market's prices use) every
/// few seconds instead; null in tests.
Future<double?> Function()? get liveOunceFetch => Platform.environment.containsKey('FLUTTER_TEST') ? null : _spot;

Future<double?> _spot() async {
  try {
    final j = jsonDecode(await httpFetch(WorldGoldParser.url));
    final v = j is Map ? j['spot_usd_oz'] : null;
    final o = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    return o != null && o >= 500 && o <= 50000 ? o : null;
  } catch (_) {
    return null;
  }
}
