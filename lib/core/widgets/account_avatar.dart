/// «صورة الحساب» (Saudi base, owner 2026-12-30): the account chip and the
/// account sheet show the account's own picture instead of its letter; the
/// sheet adds, changes and removes it. Dar Dahab keeps the letter only.
library;

import 'package:flutter/foundation.dart' show kIsWeb, Uint8List;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/avatar/avatar_shrink.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/pieces/photo_shrink.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show showAppSheet, showToast, askConfirm;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// The photo as picked, unchanged (null = cancelled). Tests override it.
final avatarPickerProvider = Provider<Future<Uint8List?> Function({required bool camera})>(
  (ref) => ({required camera}) async {
    // The phone hands over a small upright copy; the browser the original
    // file, turned upright by its own decoder first.
    final x = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: kIsWeb ? null : 1024,
      maxHeight: kIsWeb ? null : 1024,
      imageQuality: kIsWeb ? null : 95,
    );
    final bytes = await x?.readAsBytes();
    if (bytes == null || !kIsWeb) return bytes;
    return await shrinkPhoto(bytes) ?? bytes;
  },
);

/// Camera offered next to the gallery (not on Windows, nor in tests).
final avatarCameraProvider = Provider<bool>((ref) {
  try {
    return ImagePicker().supportsImageSource(ImageSource.camera);
  } catch (_) {
    return false;
  }
});

/// The round picture, or the letter on the shop's dark colour.
class AccountAvatar extends ConsumerWidget {
  const AccountAvatar({super.key, required this.user, required this.radius, required this.fontSize});
  final AppUser user;
  final double radius, fontSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final pic = ref.watch(myAvatarProvider).value;
    if (pic == null) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: c.ink,
        child: Text(user.initial, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700, color: c.onInk)),
      );
    }
    return CircleAvatar(key: const ValueKey('avatarPicture'), radius: radius, backgroundColor: c.ink, backgroundImage: MemoryImage(pic));
  }
}

/// The sheet's avatar: tap it, or its small camera mark, to add or change
/// the picture (Saudi base only; elsewhere the plain letter).
class EditableAccountAvatar extends ConsumerStatefulWidget {
  const EditableAccountAvatar({super.key, required this.user});
  final AppUser user;

  @override
  ConsumerState<EditableAccountAvatar> createState() => _EditableAccountAvatarState();
}

class _EditableAccountAvatarState extends ConsumerState<EditableAccountAvatar> {
  bool _busy = false;

  Future<void> _choose() async {
    final store = ref.read(avatarStoreProvider);
    if (store == null || _busy) return;
    final has = ref.read(myAvatarProvider).value != null;
    final camera = ref.read(avatarCameraProvider);
    final pick = await showAppSheet<String>(
      context,
      title: has ? tr('صورة الحساب') : tr('إضافة صورة'),
      closeButton: false,
      builder: (ctx) {
        final c = ctx.shop;
        Widget row(String key, IconData icon, String text, {bool danger = false}) => ListTile(
          key: ValueKey('avatar_$key'),
          leading: Icon(icon, color: danger ? c.danger : c.value),
          title: Text(text, style: TextStyle(color: danger ? c.danger : c.value, fontWeight: FontWeight.w600)),
          onTap: () => Navigator.of(ctx).pop(key),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (camera) row('camera', Icons.photo_camera_outlined, tr('التقاط صورة')),
            row('gallery', Icons.photo_library_outlined, tr('اختيار صورة')),
            if (has) row('remove', Icons.delete_outline_rounded, tr('إزالة الصورة'), danger: true),
          ],
        );
      },
    );
    if (pick == null || !mounted) return;
    final user = widget.user.id;
    if (pick == 'remove') {
      if (!await askConfirm(context, title: tr('إزالة الصورة'), message: tr('هل تريد إزالة صورة الحساب؟'), okText: tr('إزالة'), danger: true)) return;
      await store.clear(user);
      return;
    }
    setState(() => _busy = true);
    try {
      final raw = await ref.read(avatarPickerProvider)(camera: pick == 'camera');
      if (raw == null || !mounted) return;
      final small = await shrinkAvatar(raw);
      if (!mounted) return;
      if (small == null) return showToast(context, tr('تعذّر قراءة الصورة'));
      final onServer = await store.save(user, small);
      if (mounted) showToast(context, onServer ? tr('تم حفظ الصورة ✓') : tr('تم حفظ الصورة على هذا الجهاز ✓'));
    } on PlatformException {
      if (mounted) showToast(context, tr('تعذّر فتح الصور. تحقق من السماح للتطبيق بالوصول إليها.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatar = AccountAvatar(user: widget.user, radius: 26, fontSize: 22);
    if (ref.watch(avatarStoreProvider) == null) return avatar;
    final c = context.shop;
    final has = ref.watch(myAvatarProvider).value != null;
    return Semantics(
      button: true,
      label: has ? tr('تغيير صورة الحساب') : tr('إضافة صورة للحساب'),
      child: InkWell(
        key: const ValueKey('avatarEdit'),
        customBorder: const CircleBorder(),
        onTap: _choose,
        child: SizedBox.square(
          dimension: 52,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              avatar,
              if (_busy)
                Positioned.fill(child: CircularProgressIndicator(strokeWidth: 2, color: c.primary)),
              PositionedDirectional(
                end: -3,
                bottom: -3,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(color: c.card, shape: BoxShape.circle, border: Border.all(color: c.line, width: .5)),
                  child: Icon(has ? Icons.edit_outlined : Icons.photo_camera_outlined, size: 13, color: c.value),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
