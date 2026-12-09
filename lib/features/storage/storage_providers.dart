import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/data.dart';

/// May the signed-in account see / manage the server space? Owner or developer.
final canManageStorageProvider = Provider<bool>((ref) {
  final u = ref.watch(currentUserProvider);
  return ref.watch(storageServiceProvider) != null && u != null && (u.isDeveloper || u.role == Role.owner);
});

/// Latest server space (null = not allowed / offline). Refresh with
/// `ref.invalidate(storageStatusProvider)`.
final storageStatusProvider = FutureProvider<StorageStatus?>((ref) async {
  if (!ref.watch(canManageStorageProvider)) return null;
  try {
    return await ref.watch(storageServiceProvider)!.status();
  } catch (_) {
    return null;
  }
});
