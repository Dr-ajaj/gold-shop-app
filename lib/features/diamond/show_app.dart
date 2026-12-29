/// The page behind a link of «المعرض الحي», «الألبوم الخاص» or «شاشة الأسعار»: opened by anyone,
/// without the app and without an account. It knows only what the server's
/// `show_page` answers.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show Terms, tr;
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_theme.dart' show buildShopTheme;
import 'package:gold_shop_app/core/widgets/display_currency.dart' show LocalCur;
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/models/piece.dart' show PieceCategory;
import 'package:gold_shop_app/features/pieces/piece_art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'package:wakelock_plus/wakelock_plus.dart';

import 'price_board.dart' show BoardData, priceBoard;
import 'show_view.dart';

/// The link's ending in the address («#/tv/K7M2QX»), or null for the app itself.
String? showTokenOf(Uri address) => RegExp(r'^/?(?:tv|album|prices)/([0-9A-Za-z]{6,16})/?$').firstMatch(address.fragment)?.group(1)?.toUpperCase();

/// Where the page gets its content.
class ShowSource {
  const ShowSource({required this.page, required this.photo});

  /// The server's answer for a link; null = no such link (any more).
  final Future<Map<String, Object?>?> Function(String token) page;
  final Future<Uint8List> Function(String name) photo;

  factory ShowSource.server(SupabaseClient db) => ShowSource(
    page: (token) async => ((await db.rpc<Object?>('show_page', params: {'p_token': token})) as Map?)?.cast(),
    photo: (name) => db.storage.from('pieces').download(name),
  );
}

/// Keeps the screen lit while the pieces are on it.
class KeepAwake extends StatefulWidget {
  const KeepAwake({super.key, required this.child});
  final Widget child;

  @override
  State<KeepAwake> createState() => _KeepAwakeState();
}

class _KeepAwakeState extends State<KeepAwake> {
  // A device that cannot do it shows the pieces all the same.
  Future<void> _set({required bool on}) => WakelockPlus.toggle(enable: on).catchError((Object e) => debugPrint('screen lock: $e'));

  @override
  void initState() {
    super.initState();
    unawaited(_set(on: true));
  }

  @override
  void dispose() {
    unawaited(_set(on: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class ShowApp extends StatefulWidget {
  const ShowApp({super.key, required this.shop, required this.token, required this.source});
  final ShopConfig shop;
  final String token;
  final ShowSource source;

  /// A sold piece leaves the screen, and the price moves, within this time.
  static const every = Duration(minutes: 2);

  @override
  State<ShowApp> createState() => _ShowAppState();
}

class _ShowAppState extends State<ShowApp> {
  Timer? _t;
  bool _asked = false;
  Map<String, Object?>? _page;
  final _photos = <String, Uint8List?>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _t = Timer.periodic(ShowApp.every, (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  List<Map<String, Object?>> get _pieces => [for (final p in _page?['pieces'] as List? ?? const []) (p as Map).cast()];

  Future<void> _load() async {
    try {
      final page = await widget.source.page(widget.token);
      if (!mounted) return;
      setState(() {
        _page = page;
        _asked = true;
      });
      final names = {for (final p in _pieces) ?p['photo'] as String?};
      _photos.removeWhere((n, _) => !names.contains(n));
      for (final n in names) {
        if (_photos[n] == null) unawaited(_photo(n));
      }
    } catch (e) {
      // No connection for a while: what is on the screen stays.
      debugPrint('show page: $e');
      if (mounted && !_asked) Timer(const Duration(seconds: 5), () => mounted && !_asked ? _load() : null);
    }
  }

  Future<void> _photo(String name) async {
    try {
      final bytes = await widget.source.photo(name);
      if (mounted) setState(() => _photos[name] = bytes);
    } catch (e) {
      debugPrint('photo: $e'); // the drawing stays; asked again next time
    }
  }

  ShowItem _item(BuildContext context, Map<String, Object?> p) {
    final photo = _photos[p['photo']];
    final price = p['price'] as num?;
    return ShowItem(
      name: '${p['name']}',
      karat: (p['karat'] as num).toInt(),
      weight: (p['weight'] as num).toDouble(),
      price: price?.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},'),
      picture: ColoredBox(
        color: context.shop.soft,
        child: photo == null
            ? Padding(padding: const EdgeInsets.all(6), child: PieceArt(PieceCategory.fromName(p['category'] as String?)))
            : Image.memory(photo, fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = '${_page?['shop'] ?? widget.shop.nameAr}';
    return ProviderScope(
      overrides: [shopConfigProvider.overrideWithValue(widget.shop)],
      child: MaterialApp(
        title: name,
        debugShowCheckedModeBanner: false,
        theme: buildShopTheme(widget.shop.colors),
        locale: Locale(Terms.english ? 'en' : 'ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => Directionality(textDirection: appDirection, child: child!),
        home: Builder(
          builder: (context) {
            final logo = GoldLogo(width: 150, maskAsset: widget.shop.logoMaskAsset, semanticLabel: name);
            final page = _page;
            final items = [for (final p in _pieces) _item(context, p)];
            final gold = <int, (double, double)>{
              for (final e in (page?['gold'] as Map? ?? const {}).entries)
                ?int.tryParse('${e.key}'): (((e.value as List)[0] as num).toDouble(), ((e.value as List)[1] as num).toDouble()),
            };
            if (page?['kind'] == 'prices' && gold.isNotEmpty) {
              // v198: the shop's market (lira in the Syrian one), the ounce,
              // the dollar and the chart; an older server sends riyals alone.
              final lira = page!['currency'] == 'SYP';
              final fx = page['fx'] is List && (page['fx'] as List).length == 2 ? page['fx'] as List : null;
              final data = BoardData(
                gold: gold,
                at: DateTime.tryParse('${page['at']}'),
                logo: GoldLogo(width: 300, animate: true, maskAsset: widget.shop.logoMaskAsset, semanticLabel: name),
                currency: lira ? tr('ل.س') : LocalCur.sym,
                dark: page['dark'] != false,
                shopName: name,
                lira: lira,
                fx: fx == null ? null : ((fx[0] as num).toDouble(), (fx[1] as num).toDouble()),
                ounce: (page['ounce'] as num?)?.toDouble(),
                history: [
                  for (final h in page['history'] as List? ?? const [])
                    if (h is List && h.length == 2 && h[1] is num)
                      if (DateTime.tryParse('${h[0]}') case final t?) (t, (h[1] as num).toDouble()),
                ],
              );
              return KeepAwake(child: priceBoard(data, design: '${page['design'] ?? ''}'));
            }
            if (page == null || items.isEmpty) {
              return Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      logo,
                      if (_asked) ...[
                        const SizedBox(height: 24),
                        Text(page == null ? tr('هذا الرابط لم يعد متاحاً') : page['kind'] == 'prices' ? tr('لا يوجد سعر بعد') : tr('لا توجد قطع معروضة الآن'), style: TextStyle(fontSize: 16, color: context.shop.label)),
                      ],
                    ],
                  ),
                ),
              );
            }
            // The server prices the pieces in riyals, or in lira for a shop
            // in the Syrian market (v200); this page has no currency of its own.
            final currency = switch (page['currency']) { 'SYP' => tr('ل.س'), 'USD' => r'$', _ => tr('ر.س') };
            return Scaffold(
              body: page['kind'] == 'album'
                  ? AlbumView(items: items, logo: logo, shopName: name, customer: '${page['customer'] ?? ''}', currency: currency)
                  : KeepAwake(child: ShowScreen(items: items, logo: logo, currency: currency, seconds: (page['seconds'] as num?)?.toInt() ?? 10)),
            );
          },
        ),
      ),
    );
  }
}
