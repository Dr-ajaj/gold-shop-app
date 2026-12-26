/// Locked tools (REFERENCE §26, decision 2026-12-14 17:55): a tool the shop
/// has not opened stays VISIBLE in its normal look, with a small tilted lock
/// in its corner. A tap gives a small press and says it is locked, with
/// «راسل الدعم» for the owner. The developer opens it per shop from the hub.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:material_ui/material_ui.dart';

/// Tap on a settings tool the shop's plan keeps closed (`settings_tools`).
String get settingsToolLockedMessage => tx('هذه الأداة متاحة في النسخة الكاملة', 'هذه الأداة متاحة في النسخة الكاملة');

/// Tool keys (public.features.key on the server).
abstract final class ToolKeys {
  static const scrap = 'scrap';
  static const workshop = 'workshop';
}

/// Small tilted lock in the top corner of [child] (on the reading start side).
class LockBadge extends StatelessWidget {
  const LockBadge({super.key, required this.child, this.locked = true, this.size = 14});
  final Widget child;
  final bool locked;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (!locked) return child;
    final c = context.shop;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough, // same size as without the lock
      children: [
        child,
        PositionedDirectional(
          top: -size * .45,
          start: -size * .55,
          child: ExcludeSemantics(
            child: Transform.rotate(
              angle: -.38,
              child: Container(
                key: const ValueKey('lockBadge'),
                width: size + 4,
                height: size + 4,
                decoration: BoxDecoration(
                  color: c.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.line, width: .5),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.lock_rounded, size: size * .72, color: c.primaryPress),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A whole tab the shop's package keeps closed (v172): its title and the note.
class LockedTab extends ConsumerWidget {
  const LockedTab({super.key, required this.tool, required this.title, required this.message, required this.builder});
  final String tool, title, message;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(featureOpenProvider(tool))) return builder(context);
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 12),
                LockedToolNote(message),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A button that sends an invoice or a statement: the small lock on it while
/// sending is closed (the tap then says so, see `ensureCanSend`).
class SendLock extends ConsumerWidget {
  const SendLock({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LockBadge(locked: !ref.watch(featureOpenProvider(Features.whatsapp)), child: child);
}

/// A short press-in when tapped (off when animations are disabled).
class PressBounce extends StatefulWidget {
  const PressBounce({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  State<PressBounce> createState() => _PressBounceState();
}

class _PressBounceState extends State<PressBounce> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down && !still ? .9 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// «راسل الدعم» for the owner (the support chat is owner-only).
bool _canMessageSupport(WidgetRef ref) {
  final user = ref.watch(currentUserProvider);
  return user?.role == Role.owner && !(user?.isDeveloper ?? false) && ref.watch(supportChatProvider) != null;
}

void _openSupport(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SupportChatPage()));

/// One line under a locked option: «الأداة مقفولة لهالمحل».
class LockedToolNote extends ConsumerWidget {
  const LockedToolNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final support = _canMessageSupport(ref);
    return Container(
      key: const ValueKey('lockedToolNote'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(Icons.lock_rounded, size: 18, color: c.primaryPress),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.6, color: c.value))),
          if (support)
            TextButton(
              onPressed: () => _openSupport(context),
              child: Text(tx('راسل الدعم', 'مراسلة الدعم'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primaryPress)),
            ),
        ],
      ),
    );
  }
}

/// Whole-page state of a locked tool (the الورشة tab).
class LockedToolPage extends ConsumerWidget {
  const LockedToolPage({super.key, required this.title, required this.about, required this.icon});
  final String title, about;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final support = _canMessageSupport(ref);
    return SafeArea(
      bottom: false,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: GCard(
              semanticsLabel: tx('$title مقفلة', tr('{0} غير مفعّلة', [title])),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: LockBadge(
                      size: 22,
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle),
                        child: Icon(icon, size: 30, color: c.primaryPress),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(tx('$title مقفلة لهذا المحل', tr('{0} غير مفعّلة لهذا المحل', [title])), textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c.value)),
                  const SizedBox(height: 8),
                  Text(
                    support ? tx('$about لتفعيلها راسل الدعم.', tr('{0} لتفعيلها تواصل مع الدعم.', [about])) : tr('{0} لتفعيلها تواصل مع صاحب المحل.', [about]),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, height: 1.7, color: c.label),
                  ),
                  if (support) ...[
                    const SizedBox(height: 16),
                    Center(
                      child: FilledButton.icon(
                        key: const ValueKey('lockedSupport'),
                        onPressed: () => _openSupport(context),
                        icon: const Icon(Icons.chat_bubble_outline, size: 18),
                        label: Text(tx('راسل الدعم', 'مراسلة الدعم')),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A locked tool shows its real look (decision 2026-12-15): what is inside
/// and how it looks, faded a little, but nothing can be tapped, typed or
/// saved. A tap anywhere only says it is locked.
class LockedLook extends StatelessWidget {
  const LockedLook({super.key, required this.child, required this.message});
  final Widget child;
  final String message;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showToast(context, message),
      child: Semantics(
        key: const ValueKey('lockedLook'),
        label: message,
        child: ExcludeSemantics(
          child: AbsorbPointer(
            child: Opacity(opacity: .6, child: child),
          ),
        ),
      ),
    );
  }
}
