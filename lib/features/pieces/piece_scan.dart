/// «قراءة الباركود»: the round button, its sheet (camera, reader or typing)
/// and what a code does in the sale form.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'code_camera.dart';
import 'piece_code.dart';
import 'piece_form.dart';
import 'piece_widgets.dart';

/// Switch «قراءة باركود القطعة» of the control hub; needs «المعروضات».
final pieceCodeOpenProvider = Provider<bool>((ref) => ref.watch(piecesRepoProvider) != null && ref.watch(featureOpenProvider(Features.pieceBarcode)));

/// Character of a key by its PLACE on a US keyboard ('' = not printable):
/// readers send places, and Windows may be on the Arabic layout.
String keyChar(PhysicalKeyboardKey key, {required bool shift}) {
  final u = key.usbHidUsage;
  if (u >= 0x00070004 && u <= 0x0007001d) {
    final c = String.fromCharCode(0x61 + u - 0x00070004);
    return shift ? c.toUpperCase() : c;
  }
  if (u >= 0x0007001e && u <= 0x00070027) return (shift ? '!@#\$%^&*()' : '1234567890')[u - 0x0007001e];
  if (u >= 0x00070059 && u <= 0x00070062) return '1234567890'[u - 0x00070059];
  const more = {
    0x0007002c: '  ', 0x0007002d: '-_', 0x0007002e: '=+', 0x0007002f: '[{', 0x00070030: ']}', 0x00070031: r'\|', 0x00070033: ';:',
    0x00070034: '\'"', 0x00070035: '`~', 0x00070036: ',<', 0x00070037: '.>', 0x00070038: '/?', 0x00070054: '//', 0x00070055: '**',
    0x00070056: '--', 0x00070057: '++', 0x00070063: '..',
  };
  return more[u]?[shift ? 1 : 0] ?? '';
}

/// Listens to a USB / Bluetooth reader while [child] is on the front page.
/// [whileTyping] = also when a text field has the focus.
class ReaderListener extends StatefulWidget {
  const ReaderListener({super.key, required this.onCode, required this.child, this.whileTyping = false});
  final ValueChanged<String> onCode;
  final bool whileTyping;
  final Widget child;

  @override
  State<ReaderListener> createState() => _ReaderListenerState();
}

class _ReaderListenerState extends State<ReaderListener> {
  final _keys = ReaderKeys();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (!widget.whileTyping && FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.tab) {
      final code = _keys.end(e.timeStamp);
      if (code == null) return false;
      widget.onCode(code);
      return true;
    }
    final c = keyChar(e.physicalKey, shift: HardwareKeyboard.instance.isShiftPressed);
    if (c.isNotEmpty) _keys.char(c, e.timeStamp);
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Round button beside a field, the size of the + of «المعروضات».
class CodeButton extends StatelessWidget {
  const CodeButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Tooltip(
      message: tr('قراءة الباركود'),
      child: SizedBox.square(
        dimension: 48,
        child: IconButton(
          onPressed: onPressed,
          style: IconButton.styleFrom(backgroundColor: c.primary, foregroundColor: c.onPrimary, shape: const CircleBorder()),
          icon: const Icon(Icons.qr_code_scanner_rounded, size: 24),
        ),
      ),
    );
  }
}

/// Opens the sheet; the code as read, or null when closed.
Future<String?> readCode(BuildContext context) => showAppSheet<String>(context, title: tr('قراءة الباركود'), builder: (_) => const _CodeSheet());

class _CodeSheet extends ConsumerStatefulWidget {
  const _CodeSheet();

  @override
  ConsumerState<_CodeSheet> createState() => _CodeSheetState();
}

class _CodeSheetState extends ConsumerState<_CodeSheet> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // The reader types here at once; on a phone the keyboard would cover the camera.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ref.read(codeCameraProvider) == null || isDesktopLayout(context))) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _use(String raw) {
    if (_done || !mounted || cleanCode(raw).isEmpty) return;
    _done = true;
    Navigator.of(context).pop(raw);
  }

  @override
  Widget build(BuildContext context) {
    final camera = ref.watch(codeCameraProvider);
    return ReaderListener(
      whileTyping: true,
      onCode: _use,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (camera != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(height: 240, child: camera(_use)),
            ),
            const SizedBox(height: 12),
          ],
          Field(
            label: tr('رقم الباركود'),
            child: AppInput(
              key: const ValueKey('codeText'),
              controller: _text,
              focusNode: _focus,
              ltr: true,
              onSubmitted: _use,
              onChanged: (_) => setState(() {}),
              semanticsLabel: tr('رقم الباركود'),
            ),
          ),
          PillButton(label: tr('بحث'), key: const ValueKey('codeSearch'), onPressed: cleanCode(_text.text).isEmpty ? null : () => _use(_text.text)),
        ],
      ),
    );
  }
}

/// What [raw] does in the sale form: picks its piece, asks between pieces of
/// one model, or offers to add an unknown one with its code kept.
Future<void> useCodeInSale(
  BuildContext context,
  WidgetRef ref,
  String raw, {
  required Set<String> taken,
  required ValueChanged<ShopPiece> onPick,
  required ValueChanged<TagData> onTag,
}) async {
  final repo = ref.read(piecesRepoProvider);
  if (repo == null) return;
  final all = await ref.read(availablePiecesProvider.future);
  if (!context.mounted) return;
  switch (findByCode(raw, all)) {
    case CodeFound(:final piece):
      taken.contains(piece.id) ? showToast(context, tr('القطعة مضافة إلى هذا البيع')) : onPick(piece);
    case CodeSeveral(:final pieces):
      final left = [for (final p in pieces) if (!taken.contains(p.id)) p];
      if (left.isEmpty) return showToast(context, tr('القطعة مضافة إلى هذا البيع'));
      final p = left.length == 1
          ? left.single
          : await showAppSheet<ShopPiece>(context, title: tr('اختر القطعة'), builder: (ctx) => PieceGrid(pieces: left, onTap: (p) => Navigator.of(ctx).pop(p)));
      if (p != null && context.mounted) onPick(p);
    case CodeUnknown(:final code, :final data):
      if (code.isEmpty) return;
      final gone = await repo.isGone(code);
      if (!context.mounted) return;
      if (!(ref.read(currentRoleProvider)?.canEditStock ?? false)) {
        if (gone || data == null) return showToast(context, gone ? tr('هذه القطعة مباعة أو غير متوفرة') : tr('لا توجد قطعة بهذا الباركود'));
        return onTag(data);
      }
      final full = repo.addBlocked;
      if (full != null) return showToast(context, full);
      if (gone && !await askConfirm(context, title: tr('القطعة غير متوفرة'), message: tr('هذه القطعة مباعة أو غير متوفرة. هل تريد إضافة قطعة جديدة بالباركود نفسه؟'), okText: tr('إضافة'))) return;
      if (!context.mounted) return;
      final p = await showPieceForm(context, code: code, data: data);
      if (p != null && context.mounted) onPick(p);
  }
}
