/// «إضافة قطعة» / «تعديل القطعة» sheet of «المعروضات».
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/pieces/photo_shrink.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'piece_code.dart';
import 'piece_logic.dart';
import 'piece_scan.dart';
import 'piece_widgets.dart';
import 'stickers_page.dart' show showPieceQr;

/// Returns the encoded image, or null when cancelled (tests override it).
final piecePhotoPickerProvider = Provider<Future<Uint8List?> Function({required bool camera})>(
  (ref) => ({required camera}) async {
    final source = camera ? ImageSource.camera : ImageSource.gallery;
    if (!ref.read(featureOpenProvider(Features.photoWebp))) {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 1000, maxHeight: 1000, imageQuality: 85);
      return x?.readAsBytes();
    }
    // The phone's own resizing is kept (nearly lossless, WebP does the
    // squeezing); the browser and Windows hand over the original file.
    final x = await ImagePicker().pickImage(source: source, maxWidth: kIsWeb ? null : 1000, maxHeight: kIsWeb ? null : 1000, imageQuality: kIsWeb ? null : 100);
    final bytes = await x?.readAsBytes();
    return bytes == null ? null : await shrinkPhoto(bytes) ?? bytes;
  },
);

final _cameraAvailableProvider = Provider<bool>((ref) => ImagePicker().supportsImageSource(ImageSource.camera));

/// Opens the form; returns the saved piece (null = cancelled or deleted).
/// [code], [data]: what was read from the tag of a new piece.
Future<ShopPiece?> showPieceForm(BuildContext context, {ShopPiece? piece, String? code, TagData? data}) =>
    showAppSheet<ShopPiece>(context, title: piece == null ? tr('إضافة قطعة جديدة') : tr('تعديل القطعة رقم {0}', [piece.number]), builder: (_) => _PieceForm(piece, code, data));

class _PieceForm extends ConsumerStatefulWidget {
  const _PieceForm(this.piece, this.code, this.data);
  final ShopPiece? piece;
  final String? code;
  final TagData? data;

  @override
  ConsumerState<_PieceForm> createState() => _PieceFormState();
}

class _PieceFormState extends ConsumerState<_PieceForm> {
  late final _code = TextEditingController(text: widget.piece?.barcode ?? widget.code);
  late final _name = TextEditingController(text: widget.piece?.name ?? widget.data?.name);
  late final _weight = TextEditingController(text: _num(widget.piece?.weight ?? widget.data?.weight));
  late final _making = TextEditingController(text: _makingText());
  late PieceCategory _category = widget.piece?.category ?? PieceCategory.rings;
  late int _karat = widget.piece?.karat ?? widget.data?.karat ?? ref.read(shopSettingsProvider).value?.selKarat ?? 21;
  late Uint8List? _photo = widget.piece?.photo;
  String _err = '';
  bool _busy = false;

  double get _rate => DispCur.rate > 0 ? DispCur.rate : 1;

  static String _num(double? v) => v == null ? '' : jsNum(v);

  String _makingText() {
    final m = widget.piece?.makingUsd ?? 0;
    return m > 0 ? jsNum((m * _rate * 100).round() / 100) : '';
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _weight.dispose();
    _making.dispose();
    super.dispose();
  }

  /// The piece as typed; the error is Arabic and null when it can be saved.
  (ShopPiece, String?) _read() {
    final weight = parseNum(_weight.text);
    final raw = _making.text.trim();
    // Untouched text keeps the exact saved charge (no rounding drift).
    final making = raw == _makingText() ? widget.piece?.makingUsd ?? 0.0 : (raw.isEmpty ? 0.0 : parseNum(raw) / _rate);
    final okWeight = weight.isFinite && weight > 0;
    final okMaking = making.isFinite && making >= 0;
    final old = widget.piece;
    final code = cleanCode(_code.text);
    final p = ShopPiece(
      id: old?.id ?? 'new',
      number: old?.number ?? 0,
      name: _name.text.trim(),
      category: _category,
      karat: _karat,
      weight: okWeight ? weight : 0,
      makingUsd: okMaking ? making : 0,
      barcode: code.isEmpty ? null : code,
      photo: _photo,
      // Kept unless a new photo was picked.
      photoPath: _photo == null ? old?.photoPath : null,
      saleId: old?.saleId,
      createdAt: old?.createdAt,
    );
    final err = p.name.isEmpty
        ? tr('أدخل اسم القطعة')
        : !okWeight
        ? tr('أدخل وزن القطعة')
        : !okMaking
        ? tr('المصنعية غير صحيحة')
        : null;
    return (p, err);
  }

  Future<void> _pick({required bool camera}) async {
    if (_busy) return;
    setState(() => _busy = true); // no saving before the photo is ready
    try {
      final bytes = await ref.read(piecePhotoPickerProvider)(camera: camera);
      if (bytes != null && mounted) setState(() => _photo = bytes);
    } on PlatformException {
      if (mounted) setState(() => _err = tr('تعذّر فتح الصور. تحقق من السماح للتطبيق بالوصول إليها.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Reads the tag; what it says fills only what is still empty.
  Future<void> _readCode() async {
    final raw = await readCode(context);
    if (raw == null || !mounted) return;
    final d = readTagData(raw);
    setState(() {
      _code.text = cleanCode(raw);
      if (_name.text.trim().isEmpty) _name.text = d?.name ?? '';
      if (_weight.text.trim().isEmpty) _weight.text = _num(d?.weight);
      if (widget.piece == null) _karat = d?.karat ?? _karat;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final (p, err) = _read();
    if (err != null) {
      setState(() => _err = err);
      return;
    }
    setState(() => _busy = true);
    try {
      final piece = widget.piece == null
          ? ShopPiece(id: newId(), number: 0, name: p.name, category: p.category, karat: p.karat, weight: p.weight, makingUsd: p.makingUsd, barcode: p.barcode, photo: p.photo)
          : p;
      final saved = await ref.read(piecesRepoProvider)!.save(piece);
      if (!mounted) return;
      showToast(context, tr('تم حفظ القطعة ✓'));
      Navigator.of(context).pop(saved);
    } on DataException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = e.messageAr;
        });
      }
    }
  }

  Future<void> _delete() async {
    final p = widget.piece!;
    final ok = await askConfirm(context, title: tr('حذف القطعة'), message: tr('هل تريد حذف «{0}» من المعروضات؟', [p.name]), okText: tr('حذف'));
    if (!ok || !mounted) return;
    try {
      await ref.read(piecesRepoProvider)!.delete(p.id);
      if (mounted) Navigator.of(context).pop();
    } on DataException catch (e) {
      if (mounted) setState(() => _err = e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (draft, _) = _read();
    final pick = ref.watch(shopSettingsProvider).value?.pricePick ?? Side.sell;
    final price = draft.weight > 0 ? pieceTotalUsd(draft, ref.watch(pricesStateProvider).value, pick) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(width: 170, height: 136, child: PiecePicture(draft)),
          ),
        ),
        const SizedBox(height: 10),
        if (ref.watch(_cameraAvailableProvider))
          TwoCols(
            PillButton(label: tr('التقاط صورة'), kind: BtnKind.ghost, small: true, onPressed: () => _pick(camera: true)),
            PillButton(label: tr('اختيار صورة'), kind: BtnKind.ghost, small: true, onPressed: () => _pick(camera: false)),
          )
        else
          PillButton(label: tr('اختيار صورة'), kind: BtnKind.ghost, small: true, onPressed: () => _pick(camera: false)),
        const SizedBox(height: 12),
        if (ref.watch(pieceCodeOpenProvider))
          Field(
            label: tr('الباركود (اختياري)'),
            child: Row(
              children: [
                Expanded(child: AppInput(key: const ValueKey('pieceCode'), controller: _code, ltr: true, semanticsLabel: tr('الباركود'))),
                const SizedBox(width: 8),
                CodeButton(key: const ValueKey('pieceReadCode'), onPressed: _readCode),
              ],
            ),
          ),
        Field(
          label: tr('اسم القطعة'),
          child: AppInput(key: const ValueKey('pieceName'), controller: _name, semanticsLabel: tr('اسم القطعة')),
        ),
        TwoCols(
          Field(
            label: tr('الصنف'),
            child: SelectBox<PieceCategory>(
              value: _category,
              items: [for (final k in PieceCategory.values) (k, k.labelAr)],
              onChanged: (k) => setState(() => _category = k),
              semanticsLabel: tr('الصنف'),
            ),
          ),
          Field(
            label: tr('العيار'),
            child: SelectBox<int>(
              value: _karat,
              items: [for (final k in formKarats) (k, '$k')],
              onChanged: (k) => setState(() => _karat = k),
              numeric: true,
              semanticsLabel: tr('العيار'),
            ),
          ),
        ),
        TwoCols(
          Field(
            label: tr('الوزن (جم)'),
            child: AppInput(key: const ValueKey('pieceWeight'), controller: _weight, numeric: true, semanticsLabel: tr('وزن القطعة بالجرام'), onChanged: (_) => setState(() {})),
          ),
          Field(
            label: tr('المصنعية لكل جرام ({0})', [DispCur.sym]),
            child: AppInput(key: const ValueKey('pieceMaking'), controller: _making, numeric: true, hint: '0', semanticsLabel: tr('المصنعية لكل جرام'), onChanged: (_) => setState(() {})),
          ),
        ),
        Kv(tr('السعر الآن'), price == null ? '—' : DispCur.money(price)),
        const SizedBox(height: 4),
        SmallText(tr('يُحسب السعر تلقائيًا: الوزن × (سعر الجرام الحالي + المصنعية).'), size: 12),
        ErrText(_err),
        const SizedBox(height: 8),
        TwoCols(
          PillButton(label: tr('حفظ'), onPressed: _busy ? null : _save),
          PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: () => Navigator.of(context).pop()),
        ),
        if (widget.piece != null) ...[
          const SizedBox(height: 10),
          if (ref.watch(featureOpenProvider(Features.pieceQr))) ...[
            PillButton(label: tr('رمز QR للقطعة'), kind: BtnKind.ghost, small: true, onPressed: () => showPieceQr(context, widget.piece!)),
            const SizedBox(height: 10),
          ],
          PillButton(label: tr('حذف القطعة'), kind: BtnKind.danger, small: true, onPressed: _delete),
        ],
      ],
    );
  }
}
