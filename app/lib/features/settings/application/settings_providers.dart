import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/native/mv2_native_bridge.dart';

/// Real app version, read from the platform bundle info (the
/// `version:` line in `pubspec.yaml`).
///
/// Rendered as `未知` only while the platform answer is pending or missing
/// (e.g. widget tests) — there is no canned fallback value.
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return info.version;
});

/// Attach the same version line to every feedback export.
final feedbackEnvironmentProvider = FutureProvider.autoDispose<String>((
  ref,
) async {
  final bridge = ref.watch(nativeBridgeProvider);
  final version = (await ref.watch(appVersionProvider.future)).trim();
  if (version.isEmpty) throw StateError('未取得应用版本');
  final device = await bridge.feedbackDevice();
  return 'MV2 $version · ${device.system} · ${device.model}';
}, retry: (_, _) => null);
