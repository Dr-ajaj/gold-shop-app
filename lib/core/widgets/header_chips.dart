import 'package:gold_shop_app/features/chat/chat_pages.dart';
import 'package:gold_shop_app/features/chat/chat_providers.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:gold_shop_app/features/support_chat/support_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_providers.dart';
import 'package:gold_shop_app/core/widgets/pill_button.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/pages/account_sheets.dart';

/// Rounded 30 px chip used in the header row (`.chip` / `.freeb`).
class HeaderChip extends StatelessWidget {
  const HeaderChip({super.key, required this.child, required this.onTap, required this.label, this.soft = false});
  final Widget child;
  final VoidCallback? onTap;
  final String label;
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: soft ? c.soft : c.card,
        shape: StadiumBorder(side: BorderSide(color: c.line, width: .5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 30,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 5, end: 12),
              child: DefaultTextStyle.merge(
                style: TextStyle(fontSize: 12, color: c.value),
                child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [child])),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Avatar initial + name of the signed-in user; tap opens the account sheet
/// (name, e-mail, role, sign out) unless [onTap] is given.
class AccountChip extends ConsumerWidget {
  const AccountChip({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(currentUserProvider);
    if (u == null) return const SizedBox.shrink();
    final c = context.shop;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .6),
      child: HeaderChip(
        label: tr('الحساب: {0}', [u.displayName]),
        onTap: onTap ?? () => showAccountSheet(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Badge(
                key: const ValueKey('chatDot'),
                isLabelVisible: ref.watch(chatUnreadProvider) > 0 || ref.watch(supportAcceptedProvider),
                backgroundColor: c.danger,
                smallSize: 9,
                child: CircleAvatar(
                  radius: 11,
                  backgroundColor: c.ink,
                  child: Text(u.initial, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.onInk)),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(child: Text(u.displayName, overflow: TextOverflow.ellipsis, maxLines: 1)),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showAccountSheet(BuildContext context) => isDesktopLayout(context)
    ? showDesktopDialog<void>(
        context,
        background: context.shop.card,
        closeButton: false,
        builder: (_) => const Padding(padding: EdgeInsets.only(top: 24), child: _AccountSheet()),
      )
    : showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        backgroundColor: context.shop.card,
        builder: (_) => const _AccountSheet(),
      );

class _AccountSheet extends ConsumerStatefulWidget {
  const _AccountSheet();
  @override
  ConsumerState<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<_AccountSheet> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final u = ref.watch(currentUserProvider);
    final sync = ref.watch(syncStateProvider).value;
    final c = context.shop;
    if (u == null) return const SizedBox(height: 80);
    return SafeArea(
      // Short screens (a phone on its side) scroll it.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: c.ink,
                  child: Text(u.initial, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.onInk)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(u.displayName, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontFamily: AppFonts.heading, color: c.value)),
                      Directionality(textDirection: TextDirection.ltr, child: Text(u.email, style: TextStyle(color: c.label, fontSize: 13))),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line, width: .5)),
                        child: Text(u.role.labelAr, style: TextStyle(fontSize: 12, color: c.value)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (sync != null) ...[const SizedBox(height: 16), const SyncChip(expand: true)],
            const SizedBox(height: 16),
            const _LanguageRow(),
            const _SupportAcceptedRow(),
            const _ChatRow(),
            AccountCard(email: u.email),
            const SizedBox(height: 4),
            PillButton(
              label: tr('تسجيل الخروج'),
              kind: PillKind.danger,
              expand: true,
              busy: _busy,
              icon: const Icon(Icons.logout_rounded),
              onPressed: () async {
                setState(() => _busy = true);
                final nav = Navigator.of(context);
                try {
                  await ref.read(authServiceProvider).signOut();
                } finally {
                  if (mounted) nav.pop();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// «اللغة» of this device, right under the name (asked for on 2026-12-26; it
/// was a row of الإعدادات). Only where the shop has the switch.
class _LanguageRow extends ConsumerWidget {
  const _LanguageRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(languageOpenProvider)) return const SizedBox.shrink();
    final c = context.shop, english = ref.watch(englishProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        label: tr('اللغة'),
        container: true,
        child: Container(
          key: const ValueKey('languageRow'),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(999)),
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(Icons.language_rounded, size: 20, color: c.value),
              const SizedBox(width: 8),
              for (final (en, name) in const [(false, 'العربية'), (true, 'English')])
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: en == english,
                    child: InkWell(
                      key: ValueKey('language_${en ? 'en' : 'ar'}'),
                      customBorder: const StadiumBorder(),
                      onTap: en == english ? null : () => AppLanguage.choose(toEnglish: en),
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: en == english ? BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line, width: .5)) : null,
                        child: Text(name, style: TextStyle(fontSize: 14, color: en == english ? c.value : c.label, fontWeight: en == english ? FontWeight.w700 : FontWeight.w500)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «تم قبول طلبك، تفضل إلى المحادثة» while an accepted chat is not opened yet.
class _SupportAcceptedRow extends ConsumerWidget {
  const _SupportAcceptedRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(supportAcceptedProvider)) return const SizedBox.shrink();
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        key: const ValueKey('supportAccepted'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        shape: StadiumBorder(side: BorderSide(color: c.primary, width: .8)),
        leading: Badge(smallSize: 9, backgroundColor: c.danger, child: Icon(Icons.support_agent_rounded, color: c.primary)),
        title: Text(supportAcceptedText, style: TextStyle(color: c.value, fontWeight: FontWeight.w700, fontSize: 14)),
        onTap: () {
          final nav = Navigator.of(context, rootNavigator: true);
          nav.pop();
          nav.push(MaterialPageRoute<void>(builder: (_) => const SupportChatPage()));
        },
      ),
    );
  }
}

/// «المراسلة», while the shop has it and there is someone to write to.
class _ChatRow extends ConsumerWidget {
  const _ChatRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if ((ref.watch(chatContactsProvider).value ?? const []).isEmpty) return const SizedBox.shrink();
    final c = context.shop;
    final unread = ref.watch(chatUnreadProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        key: const ValueKey('openChat'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        shape: StadiumBorder(side: BorderSide(color: c.line, width: .5)),
        leading: Icon(Icons.chat_bubble_outline_rounded, color: c.value),
        title: Text(tr('المراسلة'), style: TextStyle(color: c.value, fontWeight: FontWeight.w700)),
        trailing: unread == 0 ? null : Badge.count(count: unread, backgroundColor: c.danger),
        onTap: () {
          final nav = Navigator.of(context, rootNavigator: true);
          nav.pop();
          nav.push(MaterialPageRoute<void>(builder: (_) => const ChatListPage()));
        },
      ),
    );
  }
}

/// «كل شي متزامن» / «N عمليات ناطرة النت»; tap = sync now.
class SyncChip extends ConsumerWidget {
  const SyncChip({super.key, this.expand = false});
  final bool expand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncStateProvider).value ?? const SyncState();
    final c = context.shop;
    final color = s.allSynced ? c.ok : (s.online ? c.primaryPress : c.danger);
    final chip = HeaderChip(
      label: s.labelAr,
      soft: !s.allSynced,
      onTap: () => ref.read(syncServiceProvider).syncNow(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 6),
          if (s.syncing)
            SizedBox.square(dimension: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: color))
          else
            Icon(s.allSynced ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined, size: 15, color: color),
          const SizedBox(width: 6),
          Text(s.labelAr),
        ],
      ),
    );
    return expand ? Align(alignment: AlignmentDirectional.centerStart, child: chip) : chip;
  }
}

/// «مجانية · باقي N يوم» badge for the free iOS build (hidden elsewhere).
/// Red dot when ≤ 2 days left. Tap → [onTap] (opens «النسخة المجانية»).
class FreeBadge extends ConsumerWidget {
  const FreeBadge({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final svc = ref.watch(freeVersionServiceProvider);
    if (!svc.supported) return const SizedBox.shrink();
    final exp = ref.watch(freeExpiryProvider).value;
    if (exp == null) return const SizedBox.shrink();
    final c = context.shop;
    final d = exp.daysLeft;
    final text = tx('مجانية · باقي $d ${d >= 3 && d <= 10 ? 'أيام' : 'يوم'}', tr('مجانية · المتبقي {0} {1}', [d, dayUnit(d)]));
    return HeaderChip(
      label: text,
      soft: true,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 7),
          Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: d <= 2 ? c.danger : c.primary)),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// Days left of the free build (refreshed when the provider is invalidated).
final freeExpiryProvider = FutureProvider<FreeExpiry?>((ref) => ref.watch(freeVersionServiceProvider).expiry());

/// «❄ ثلج» on/off chip: shows only while the developer has a seasonal theme
/// switched on for the shop; turns it off / on on this device only. Owners
/// and staff never get a theme picker.
class SnowToggle extends ConsumerWidget {
  const SnowToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(activeSeasonalThemeProvider);
    if (theme == null) return const SizedBox.shrink();
    final on = ref.watch(seasonalThemeStateProvider.select((s) => s.value?.enabled ?? true));
    final c = context.shop;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        toggled: on,
        child: HeaderChip(
          key: const ValueKey('snowToggle'),
          label: theme.switchLabelAr,
          onTap: () => ref.read(seasonalThemeStoreProvider).setEnabled(!on),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 5),
              Icon(Icons.ac_unit_rounded, size: 14, color: c.primary),
              const SizedBox(width: 4),
              Text(theme.switchLabelAr, style: const TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w500)),
              const SizedBox(width: 7),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 28,
                height: 16,
                padding: const EdgeInsets.all(2),
                alignment: on ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                decoration: BoxDecoration(color: on ? c.primary : c.line, borderRadius: BorderRadius.circular(999)),
                child: Container(width: 12, height: 12, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
