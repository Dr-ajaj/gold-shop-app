import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/placeholder_view.dart';

/// Main page: بيع / شراء segments (screens come in a later task).
class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  bool _sale = true;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    Widget seg(String label, bool selected, VoidCallback onTap) => Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? c.card : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: selected ? Border.all(color: c.line, width: .5) : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? c.value : c.label,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  seg('بيع', _sale, () => setState(() => _sale = true)),
                  const SizedBox(width: 4),
                  seg('شراء', !_sale, () => setState(() => _sale = false)),
                ],
              ),
            ),
          ),
          Expanded(child: PlaceholderView(title: _sale ? 'المبيعات' : 'المشتريات')),
        ],
      ),
    );
  }
}
