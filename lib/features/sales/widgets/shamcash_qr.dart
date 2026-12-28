import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/pieces/photo_shrink.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart' show askConfirm, showToast;

/// Shows the shop's Sham Cash receive code over the screen so the customer
/// can scan it. Pinch to zoom; tap outside or «إغلاق» to close.
Future<void> showShamCashQr(BuildContext context, String asset) =>
    _showQr(context, Image.asset(asset, fit: BoxFit.contain, semanticLabel: tr('كود شام كاش')));

/// The code the shop added in the app (the Saudi base app, REFERENCE §74), with
/// two small buttons for whoever may change it.
Future<void> _showStoredQr(BuildContext context, Uint8List bytes, {VoidCallback? onReplace, VoidCallback? onDelete}) => _showQr(
  context,
  Image.memory(bytes, key: const ValueKey('shamcashQrImage'), fit: BoxFit.contain, semanticLabel: tr('كود شام كاش')),
  actions: [
    if (onReplace != null) (const ValueKey('shamcashQrReplace'), Icons.photo_library_outlined, tr('تغيير الكود'), onReplace),
    if (onDelete != null) (const ValueKey('shamcashQrDelete'), Icons.delete_outline_rounded, tr('حذف الكود'), onDelete),
  ],
);

Future<void> _showQr(BuildContext context, Widget image, {List<(Key, IconData, String, VoidCallback)> actions = const []}) => showDialog<void>(
  context: context,
  barrierColor: const Color(0xE6000000),
  builder: (ctx) => Dialog(
    backgroundColor: Colors.transparent,
    insetPadding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: InteractiveViewer(
            maxScale: 4,
            child: ClipRRect(borderRadius: BorderRadius.circular(20), child: image),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 12),
          ),
          child: Text(tr('إغلاق')),
        ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (key, icon, label, onTap) in actions)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: TextButton.icon(
                    key: key,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onTap();
                    },
                    style: TextButton.styleFrom(foregroundColor: Colors.white70, shape: const StadiumBorder(), textStyle: const TextStyle(fontSize: 12)),
                    icon: Icon(icon, size: 16),
                    label: Text(label),
                  ),
                ),
            ],
          ),
        ],
      ],
    ),
  ),
);

/// The Sham Cash code a shop adds from the app: shop settings `shamcash_qr`
/// (base64 of the small picture), so every device of the shop has it.
extension ShamCashQrX on ShopSettings {
  Uint8List? get shamcashQr {
    final v = extra['shamcash_qr'];
    if (v is! String || v.isEmpty) return null;
    try {
      return base64Decode(v);
    } on FormatException {
      return null;
    }
  }

  ShopSettings withShamcashQr(Uint8List? bytes) => copyWith(extra: {
    for (final e in extra.entries)
      if (e.key != 'shamcash_qr') e.key: e.value,
    if (bytes != null) 'shamcash_qr': base64Encode(bytes),
  });
}

/// Picks the code's picture and makes it small like a piece's photo (null =
/// cancelled). Tests override it.
final shamcashQrPickerProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => () async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1000, maxHeight: 1000, imageQuality: 90);
    final bytes = await x?.readAsBytes();
    return bytes == null ? null : await shrinkPhoto(bytes) ?? bytes;
  },
);

/// «شام كاش» was just picked as a payment method.
///
/// * A shop with its own code in shop.json (Dar Dahab): that picture, as always.
/// * The Saudi base app: the code the shop added; the first time, the owner or
///   manager is asked to add it (a picture), and it is shown from then on.
Future<void> openShamCashQr(BuildContext context) async {
  if (context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() == null) return;
  final ref = ProviderScope.containerOf(context, listen: false);
  final asset = ref.read(shopConfigProvider).shamcashQrAsset;
  if (asset != null) return showShamCashQr(context, asset);
  if (!isSaudiMode(context)) return;
  final canEdit = ref.read(currentRoleProvider)?.canEditSettings ?? false;
  final stored = ref.read(settingsRepoProvider).current.shamcashQr;
  if (stored != null) {
    return _showStoredQr(
      context,
      stored,
      onReplace: canEdit ? () => _add(context, ref) : null,
      onDelete: canEdit ? () => _delete(context, ref) : null,
    );
  }
  if (!canEdit) return showToast(context, tr('لم يُضَف كود شام كاش بعد، يضيفه صاحب المحل'));
  final add = await askConfirm(
    context,
    title: tr('كود شام كاش'),
    message: tr('أضف صورة كود الاستلام في شام كاش مرة واحدة، ليظهر للزبون كلما اخترت شام كاش.'),
    okText: tr('إضافة صورة'),
  );
  if (add && context.mounted) await _add(context, ref);
}

Future<void> _add(BuildContext context, ProviderContainer ref) async {
  final bytes = await ref.read(shamcashQrPickerProvider)();
  if (bytes == null || !context.mounted) return;
  final repo = ref.read(settingsRepoProvider);
  try {
    await repo.save(repo.current.withShamcashQr(bytes));
  } on DataException catch (e) {
    if (context.mounted) showToast(context, e.messageAr);
    return;
  }
  if (context.mounted) await openShamCashQr(context);
}

Future<void> _delete(BuildContext context, ProviderContainer ref) async {
  final sure = await askConfirm(context, title: tr('حذف كود شام كاش'), message: tr('يُطلب الكود من جديد عند اختيار شام كاش.'), okText: tr('حذف'), danger: true);
  if (!sure || !context.mounted) return;
  final repo = ref.read(settingsRepoProvider);
  try {
    await repo.save(repo.current.withShamcashQr(null));
    if (context.mounted) showToast(context, tr('تم حذف كود شام كاش'));
  } on DataException catch (e) {
    if (context.mounted) showToast(context, e.messageAr);
  }
}
