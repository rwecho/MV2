import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/features/pro/application/pro_backend.dart';
import 'package:mv2/features/pro/application/pro_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 永久买断的权益状态机：购买/恢复/未配置各分支都要落对本地缓存与状态。
class _FakeBackend implements ProBackend {
  _FakeBackend({
    this.configured = true,
    this.purchaseOutcome = ProPurchaseOutcome.success,
    this.restoreEntitles = false,
  });

  final bool configured;
  final ProPurchaseOutcome purchaseOutcome;
  final bool restoreEntitles;

  @override
  bool get isConfigured => configured;

  @override
  Future<void> ensureReady() async {
    if (!configured) throw const ProUnconfiguredException();
  }

  @override
  Future<bool> checkEntitlement() async => false;

  @override
  Future<String> appUserId() async => 'tester';

  @override
  Future<ProProduct?> fetchLifetimeProduct() async =>
      const ProProduct(title: 'MV2 永久版', price: '¥68.00');

  @override
  Future<ProPurchaseOutcome> purchaseLifetime() async => purchaseOutcome;

  @override
  Future<bool> restore() async => restoreEntitles;
}

Future<ProviderContainer> _boot(ProBackend backend) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final controller = ProController()..debugOverrideBackend(backend);
  final container = ProviderContainer(
    overrides: [proControllerProvider.overrideWith(() => controller)],
  );
  addTearDown(container.dispose);
  await container.read(proControllerProvider.future);
  return container;
}

class _ExternalRedemptionBackend extends _FakeBackend
    implements ProPurchaseSynchronizer {
  @override
  Future<bool> syncEntitlement() async => true;
}

class _PriceFailureBackend extends _FakeBackend {
  @override
  Future<bool> checkEntitlement() async => true;

  @override
  Future<ProProduct?> fetchLifetimeProduct() async =>
      throw Exception('store unavailable');
}

class _PurchaseFailureBackend extends _FakeBackend {
  @override
  Future<ProPurchaseOutcome> purchaseLifetime() async =>
      throw Exception('store unavailable');
}

void main() {
  test(
    'external redemption refresh updates and persists entitlement',
    () async {
      final container = await _boot(_ExternalRedemptionBackend());
      expect(container.read(isProProvider), isFalse);
      expect(
        await container
            .read(proControllerProvider.notifier)
            .refreshEntitlement(),
        isTrue,
      );
      expect(container.read(isProProvider), isTrue);
      expect(
        (await SharedPreferences.getInstance()).getBool('mv2.pro.entitled'),
        isTrue,
      );
    },
  );

  test(
    'price fetch failure still persists a verified permanent entitlement',
    () async {
      final container = await _boot(_PriceFailureBackend());
      expect(container.read(isProProvider), isTrue);
      expect(
        (await SharedPreferences.getInstance()).getBool('mv2.pro.entitled'),
        isTrue,
      );
    },
  );

  test(
    'store exception returns a purchase failure without escaping the UI',
    () async {
      final container = await _boot(_PurchaseFailureBackend());
      expect(
        await container.read(proControllerProvider.notifier).purchase(),
        ProPurchaseOutcome.error,
      );
      expect(container.read(isProProvider), isFalse);
    },
  );
  test('unconfigured build stays not-entitled and not purchasable', () async {
    final container = await _boot(_FakeBackend(configured: false));

    final state = container.read(proControllerProvider).value!;
    expect(state.configured, isFalse);
    expect(state.entitled, isFalse);
    expect(container.read(isProProvider), isFalse);
  });

  test('purchase success flips entitlement and persists it', () async {
    final container = await _boot(
      _FakeBackend(purchaseOutcome: ProPurchaseOutcome.success),
    );

    final outcome = await container
        .read(proControllerProvider.notifier)
        .purchase();

    expect(outcome, ProPurchaseOutcome.success);
    expect(container.read(isProProvider), isTrue);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('mv2.pro.entitled'), isTrue);
  });

  test('cancelled purchase keeps the free state', () async {
    final container = await _boot(
      _FakeBackend(purchaseOutcome: ProPurchaseOutcome.cancelled),
    );

    final outcome = await container
        .read(proControllerProvider.notifier)
        .purchase();

    expect(outcome, ProPurchaseOutcome.cancelled);
    expect(container.read(isProProvider), isFalse);
  });

  test('pending purchase does not grant entitlement yet', () async {
    final container = await _boot(
      _FakeBackend(purchaseOutcome: ProPurchaseOutcome.pending),
    );

    final outcome = await container
        .read(proControllerProvider.notifier)
        .purchase();

    expect(outcome, ProPurchaseOutcome.pending);
    expect(container.read(isProProvider), isFalse);
  });

  test('restore picks up an existing lifetime entitlement', () async {
    final container = await _boot(_FakeBackend(restoreEntitles: true));

    final entitled = await container
        .read(proControllerProvider.notifier)
        .restore();

    expect(entitled, isTrue);
    expect(container.read(isProProvider), isTrue);
  });

  test('restore without any purchase reports no entitlement', () async {
    final container = await _boot(_FakeBackend());

    final entitled = await container
        .read(proControllerProvider.notifier)
        .restore();

    expect(entitled, isFalse);
    expect(container.read(isProProvider), isFalse);
  });

  test(
    'cold start lets the backend refresh correct the cached entitlement',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'mv2.pro.entitled': true,
      });
      // 缓存说已解锁,但后端(真值)已不再报权益(退款/换绑账号):刷新后应以后端为准。
      final controller = ProController()..debugOverrideBackend(_FakeBackend());
      final container = ProviderContainer(
        overrides: [proControllerProvider.overrideWith(() => controller)],
      );
      addTearDown(container.dispose);

      await container.read(proControllerProvider.future);
      expect(container.read(isProProvider), isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('mv2.pro.entitled'), isFalse);
    },
  );

  test(
    'simultaneous restores share a single reconciliation after empty receipt',
    () async {
      final container = await _boot(_ExternalRedemptionBackend());
      final controller = container.read(proControllerProvider.notifier);
      final first = controller.restore();
      expect(identical(controller.restore(), first), isTrue);
      expect(await first, isTrue);
      expect(container.read(isProProvider), isTrue);
    },
  );
}
