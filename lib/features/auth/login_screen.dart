import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/app/routes.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';

/// Placeholder login gate (real Supabase auth comes in a later task).
class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopConfigProvider);
    final c = context.shop;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: shop.nameAr,
                    image: true,
                    child: Image.asset(shop.logoAsset, width: 230, fit: BoxFit.contain),
                  ),
                  const SizedBox(height: 8),
                  Text(shop.taglineAr, style: TextStyle(color: c.label, fontSize: 13)),
                  const SizedBox(height: 32),
                  Text('تسجيل الدخول', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(onPressed: () => context.go(Routes.main), child: const Text('دخول')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
