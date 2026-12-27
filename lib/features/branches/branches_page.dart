import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/diamond/diamond_page.dart' show DiamondPage;
import 'package:gold_shop_app/features/settings/settings_providers.dart' show membersProvider;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'branch_widgets.dart';

/// «الأفرع»: the branches of the shop, their names, and who works where. All in
/// the same app; the owner adds one and it is there for everybody.
class BranchesPage extends ConsumerWidget {
  const BranchesPage({super.key});

  Future<void> _name(BuildContext context, BranchStore s, [String? id]) async {
    final text = TextEditingController(text: id == null ? '' : s.names[id]);
    final name = await showShopSheet<String>(
      context,
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(id == null ? tr('فرع جديد') : tr('اسم الفرع')),
          LabeledField(label: tr('اسم الفرع'), controller: text, fieldKey: const ValueKey('branchName'), autofocus: true),
          const SizedBox(height: 12),
          PillButton(tr('حفظ'), block: true, onPressed: () => Navigator.pop(ctx, text.text)),
        ],
      ),
    );
    if (name == null || !context.mounted) return;
    try {
      id == null ? s.add(name) : s.rename(id, name);
    } on DataException catch (e) {
      showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final s = watchBranches(ref);
    if (s == null) return SubPage(title: tr('الأفرع'), child: const SizedBox.shrink());
    final staff = [for (final m in ref.watch(membersProvider).value ?? const <Member>[]) if (m.role != Role.owner) m];
    final full = s.limit != null && s.names.length >= s.limit!;
    return DiamondPage(
      title: tr('الأفرع'),
      start: [
        ListCard(
          children: [
            for (final e in s.names.entries)
              ListRow(
                key: ValueKey('branch_${e.key}'),
                leading: const IconBox(Icons.storefront_outlined, soft: true),
                title: e.value,
                subtitle: '${e.key == s.main ? '${tr('الفرع الرئيسي')} · ' : ''}${tr('عدد الموظفين: {0}', [fCount(staff.where((m) => !s.allBranchMembers.contains(m.id) && s.of(m.id) == e.key).length)])}',
                onTap: () => _name(context, s, e.key),
              ),
          ],
        ),
        PillButton(tr('فرع جديد'), key: const ValueKey('branchAdd'), block: true, onPressed: full ? null : () => _name(context, s)),
        if (s.limit != null)
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 16),
            child: Text(tr('{0} من {1} أفرع في باقتك', [s.names.length, s.limit]), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.label)),
          )
        else
          const SizedBox(height: 16),
      ],
      end: [
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardTitle(tr('أين يعمل كل موظف')),
              if (staff.isEmpty) Text(tr('لا يوجد موظفون بعد'), style: TextStyle(color: c.label)),
              for (final m in staff)
                InkWell(
                  key: ValueKey('staffBranch_${m.id}'),
                  onTap: () async {
                    final v = await pickBranch(context, m.label, s.names, all: true);
                    if (v == null) return;
                    s.allBranchMembers.remove(m.id);
                    v.isEmpty ? s.allBranchMembers.add(m.id) : s.assign(m.id, v);
                    s.show(s.view);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.value)),
                              Text(m.role.labelAr, style: TextStyle(fontSize: 12, color: c.label)),
                            ],
                          ),
                        ),
                        Text(s.allBranchMembers.contains(m.id) ? tr('كل الأفرع') : s.names[s.of(m.id)] ?? '', style: TextStyle(fontSize: 14, color: c.value)),
                        const SizedBox(width: 6),
                        Icon(Icons.expand_more_rounded, size: 20, color: c.label),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
