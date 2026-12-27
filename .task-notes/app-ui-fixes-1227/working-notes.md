# app-ui-fixes-1227 working notes

## Fix 1 — drop Apple-login note — DONE
- login_screen.dart: removed Opacity+Text «الدخول بحساب Apple متاح بالنسخة المدفوعة» (~line 300) and its leading SizedBox(14). Showcase/demo login (lines 88-93) untouched. Fixed stale docstring (line 13-14).
- Preview: open login screen, email mode off — note gone below «الدخول بالإيميل».

## Fix 2 — branches + owner panel shown LOCKED — SKIPPED (needs lib/data + server)
- branches is demo-only. providers.dart:148 comment: «null = a single shop (every real shop)». branchesProvider returns null for ALL real shops.
- Features enum (lib/data/sync/feature_store.dart) has NO branches/owner_panel key; no way for UI to tell "in package but off" (locked) from "single shop / not in plan".
- settings_screen.dart rows currently: `if (branches != null && isOwner)` -> owner panel; `if (branches != null && branches.canTransfer)` -> transfer. Both hidden when branches==null.
- To render LOCKED we'd need: (a) Features.branches/ownerPanel keys + server my_features reporting them (lib/data + server), (b) a provider signaling "known but closed" distinct from single-shop. All lib/data. SKIP per rules.

## Fix 3 — camera permission — investigating
## Fix 4 — category limit chosen by owner — investigating

## Fix 3 — camera permission — DONE (manifest hardening); request flow already correct
- Found: app AndroidManifest did NOT declare CAMERA; it was only merged in from mobile_scanner's plugin manifest (confirmed in pub-cache).
- image_picker_android requests CAMERA itself before capture when it's in the manifest (ImagePickerDelegate.needRequestCameraPermission). mobile_scanner auto-requests on start (autoStart=true; native MobileScannerPermissions). So both barcode + photo already prompt at the right time.
- Change: added explicit `<uses-permission android:name="android.permission.CAMERA"/>` + `<uses-feature android.hardware.camera required=false>` to android/app/src/main/AndroidManifest.xml so photo-capture still prompts even if the scanner plugin changes. No new dependency.
- NOTE: couldn't repro his exact complaint (no transcript/device). Needs a real-phone try (barcode + «التقاط صورة»). If the bug is a denied-permission re-prompt / open-settings flow, that would need permission_handler (new dep) — not added.
- test: widget_test + piece_scan_test pass; flutter analyze clean.

## Fix 4 — category limit chosen by owner — SKIPPED (needs lib/data + server)
- Category cap is a developer/plan limit: enforced in lib/data/fake/fake_pieces.dart `_checkLimits` via `b.features.limit(Features.displayPieces,'categories')`, sourced only from server `my_features.limits`. Message literally says «تواصل مع المطوّر لزيادة العدد».
- No owner-writable field/provider exists. Letting the owner set it needs: (a) server: an owner-settable category-limit (column/RPC or writable limits entry) + server enforcement honoring it within any hard plan cap; (b) lib/data: a repo write method + change `_limit('categories')`/enforcement (fake_pieces.dart + real supabase pieces repo) to use owner value; (c) UI picker (lib/features, the only part I may do). UI alone is non-functional without (a)+(b). SKIP per rules.

## Test touch-up
- test/widget_test.dart line 67: flipped Apple-note assertion from findsOneWidget -> findsNothing (matches Fix 1).
