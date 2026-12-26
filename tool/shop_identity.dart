// Puts one shop's identity (name, icon, colours) into every platform that
// can't read the shop's shop.json by itself. Run it before each build:
//
//   dart tool/shop_identity.dart [shop]     (default: $SHOP or dar_dahab)
//
// The shop's folder is shops/<shop>, or saudi/<shop> for a Saudi shop.
//
//   pubspec.yaml               only this shop's folder in the app + its icons
//   web/                       name, colours and icons of the web app
//   ios/Flutter/Shop.xcconfig  bundle id + name
//
// Android and Windows read shop.json during their own build. For dar_dahab
// the committed files already hold the result, so nothing changes.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final shop = args.isNotEmpty ? args.first : (Platform.environment['SHOP'] ?? 'dar_dahab');
  final dir = shopDir(shop);
  final cfg = File('$dir/shop.json');
  if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(shop) || !cfg.existsSync()) {
    stderr.writeln('no shop.json for $shop in shops/ or saudi/');
    exit(1);
  }
  final id = ShopIdentity.fromJson(shop, jsonDecode(cfg.readAsStringSync()) as Map<String, dynamic>, dir: dir);
  final icons = Directory('$dir/web');
  final missing = [
    for (final f in ['app_icon.png', 'app_icon_foreground.png', 'logo.png', 'logo_mask.png', for (final n in webIcons) 'web/$n'])
      if (!File('$dir/$f').existsSync()) f,
  ];
  if (missing.isNotEmpty) {
    stderr.writeln('$dir: missing ${missing.join(', ')} (python3 tool/new_shop.py makes them)');
    exit(1);
  }

  void edit(String path, String Function(String) f) => File(path).writeAsStringSync(f(File(path).readAsStringSync()));
  edit('pubspec.yaml', id.pubspec);
  edit('web/manifest.json', id.manifest);
  edit('web/index.html', id.indexHtml);
  File('ios/Flutter/Shop.xcconfig').writeAsStringSync(id.xcconfig);
  for (final n in webIcons) {
    File('${icons.path}/$n').copySync(n == 'favicon.png' ? 'web/$n' : 'web/icons/$n');
  }
  stdout.writeln('identity: ${id.appId} (${id.name})');
}

/// `shops/<shop>`, or `saudi/<shop>` when that is where its shop.json is.
String shopDir(String shop) => File('shops/$shop/shop.json').existsSync() ? 'shops/$shop' : 'saudi/$shop';

const webIcons = ['Icon-192.png', 'Icon-512.png', 'Icon-maskable-192.png', 'Icon-maskable-512.png', 'apple-touch-icon.png', 'favicon.png'];

class ShopIdentity {
  ShopIdentity({required this.shop, required this.dir, required this.appId, required this.name, required this.bg, required this.iconBg, this.splash});

  factory ShopIdentity.fromJson(String shop, Map<String, dynamic> j, {String? dir}) {
    final bg = ((j['colors'] as Map?)?['bg'] as String?) ?? '#F7F3ED';
    return ShopIdentity(
      shop: shop,
      dir: dir ?? 'shops/$shop',
      appId: (j['app_id'] as String?) ?? 'app.goldshop.${shop.replaceAll('_', '')}',
      name: (j['display_name'] as String?) ?? j['name_ar'] as String,
      bg: bg,
      iconBg: (j['icon_bg'] as String?) ?? bg,
      splash: j['country'] == 'SA' ? '${dir ?? 'shops/$shop'}/${(j['logo'] as String?) ?? 'logo.png'}' : null,
    );
  }

  final String shop, appId, name;

  /// The shop's folder.
  final String dir;

  /// Background of the app, and of its icon.
  final String bg, iconBg;

  /// Logo shown by the page itself while the web app loads (Saudi shops), the
  /// same size and place as the app's own splash screen after it.
  final String? splash;

  static final _splash = RegExp(r'  <!-- splash -->[\s\S]*?<!-- /splash -->\n');

  /// The text of a Saudi web app follows the phone's font size, the same as an
  /// installed app does (Chrome only; other browsers ignore it).
  static const _textScale = '  <meta name="text-scale" content="scale">\n';

  String get _splashHtml => '''
  <!-- splash -->
  <div id="splash" style="position:fixed;inset:0;display:flex;align-items:center;justify-content:center"><img src="assets/$splash" alt="" width="180"></div>
  <script>addEventListener('flutter-first-frame', () => document.getElementById('splash')?.remove(), {once: true});</script>
  <!-- /splash -->
''';

  /// Replaces what [re] matches after its first group; fails when it is gone,
  /// so a renamed line never leaves another shop's name in a build.
  static String _set(String s, RegExp re, String value) {
    if (!re.hasMatch(s)) throw StateError('not found: ${re.pattern}');
    return s.replaceAllMapped(re, (m) => '${m[1]}$value${m[2]}');
  }

  String pubspec(String s) {
    final assets = RegExp(r'(?:^    - (?:shops|saudi)/[^\n]*\n)+', multiLine: true);
    if (!assets.hasMatch(s)) throw StateError('no shop folder under assets');
    s = s.replaceFirst(assets, '    - $dir/\n');
    s = _set(s, RegExp(r'(: )(?:shops|saudi)/[a-z0-9_]+(/app_icon)'), dir);
    return _set(s, RegExp(r'(adaptive_icon_background: ")[^"]*(")'), iconBg);
  }

  String manifest(String s) {
    final n = jsonEncode(name);
    s = _set(s, RegExp(r'("name": )"[^\n]*"(,)'), n);
    s = _set(s, RegExp(r'("short_name": )"[^\n]*"(,)'), n);
    return _set(s, RegExp(r'("(?:background|theme)_color": ")[^"]*(")'), bg);
  }

  String indexHtml(String s) {
    final n = const HtmlEscape().convert(name);
    s = _set(s, RegExp(r'(<meta name="(?:description|apple-mobile-web-app-title)" content=")[^"]*(">)'), n);
    s = _set(s, RegExp(r'(<title>)[^<]*(</title>)'), n);
    s = _set(s, RegExp(r'(<meta name="theme-color" content=")[^"]*(">)'), bg);
    s = s.replaceAll(_splash, '').replaceAll(_textScale, '');
    if (splash != null) s = s.replaceFirst('<body>\n', '<body>\n$_splashHtml').replaceFirst('  <meta name="theme-color"', '$_textScale  <meta name="theme-color"');
    return _set(s, RegExp(r'(height:100%;background:)#[0-9A-Fa-f]{6}(\})'), bg);
  }

  String get xcconfig =>
      '// Generated by tool/shop_identity.dart for "$shop" — do not edit.\n'
      'SHOP_BUNDLE_ID=$appId\nSHOP_DISPLAY_NAME=$name\n';
}
