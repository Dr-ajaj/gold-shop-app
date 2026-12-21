import 'package:gold_shop_app/core/layout/close_x.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the shop's Sham Cash receive code over the screen so the customer
/// can scan it. Pinch to zoom; tap outside or «إغلاق» to close.
Future<void> showShamCashQr(BuildContext context, String asset) => showDialog<void>(
  context: context,
  barrierColor: const Color(0xE6000000),
  builder: (ctx) => Dialog(
    backgroundColor: Colors.transparent,
    insetPadding: const EdgeInsets.all(16),
    child: withCloseX(ctx, Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: InteractiveViewer(
            maxScale: 4,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(asset, fit: BoxFit.contain, semanticLabel: 'كود شام كاش'),
            ),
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
          child: const Text('إغلاق'),
        ),
      ],
    )),
  ),
);
