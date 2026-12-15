import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';

import 'data/update_service.dart';
import 'settings_providers.dart';

/// The «شو الجديد» video to offer now: one entry and its video address.
@immutable
class WhatsNewOffer {
  const WhatsNewOffer({required this.item, required this.videoUrl});
  final WhatsNewItem item;
  final String videoUrl;
}

/// Default video address of a release: `<download page>whats-new/<v>.mp4`.
String defaultWhatsNewVideoUrl(String shopId, String version) => '${downloadPageUrl(shopId)}whats-new/$version.mp4';

/// Newest entry not watched yet whose build is not above the running build
/// (build unknown = 0 → every entry counts). Null when signed out, with no
/// shop, or nothing to offer.
final whatsNewProvider = Provider<WhatsNewOffer?>((ref) {
  if (ref.watch(authStateProvider).value?.isSignedIn != true) return null;
  final s = ref.watch(whatsNewStateProvider).value;
  if (s == null) return null;
  final running = ref.watch(appBuildProvider);
  // Only the newest update that applies to this build: once it is watched,
  // older ones never come back.
  final newest = s.items.where((i) => running <= 0 || i.build <= running).firstOrNull;
  final item = newest == null || s.seen.contains(newest.build) ? null : newest;
  if (item == null) return null;
  final shopId = ref.watch(shopConfigProvider).shopId;
  if (shopId.isEmpty) return null;
  return WhatsNewOffer(item: item, videoUrl: item.videoUrl ?? defaultWhatsNewVideoUrl(shopId, item.version));
});
