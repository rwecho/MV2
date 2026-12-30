import 'dart:async';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mv2/app/router.dart';
import 'package:mv2/core/data/v2ex_providers.dart';
import 'package:mv2/core/deeplink/clipboard_probe.dart';
import 'package:mv2/core/deeplink/deep_link_listener.dart';
import 'package:mv2/core/network/mv2_http_client.dart';
import 'package:mv2/core/push/push_gateway.dart';
import 'package:mv2/core/push/push_providers.dart';
import 'package:mv2/core/push/push_service.dart';
import 'package:mv2/core/telemetry/mv2_analytics.dart';
import 'package:mv2/core/telemetry/mv2_events.dart';
import 'package:mv2/features/auth/application/auth_controller.dart';
import 'package:mv2/features/auth/data/auth_store.dart';
import 'package:mv2/features/auth/domain/auth_session.dart';
import 'package:mv2/shared/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_container.dart';

class _TestPushGateway implements Mv2PushGateway {
  _TestPushGateway({this.initialPayload});

  final Map<String, Object?>? initialPayload;
  final StreamController<String> _tokenRefreshes =
      StreamController<String>.broadcast();
  final StreamController<Map<String, Object?>> _opened =
      StreamController<Map<String, Object?>>.broadcast();
  final StreamController<Map<String, Object?>> _foreground =
      StreamController<Map<String, Object?>>.broadcast();

  bool _initialized = false;

  @override
  bool get isAvailable => _initialized;

  @override
  Future<void> initialize() async {
    _initialized = true;
  }

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<String?> token() async => 'fcm-tok-1';

  @override
  Stream<String> tokenRefreshes() => _tokenRefreshes.stream;

  @override
  Stream<Map<String, Object?>> opened() => _opened.stream;

  @override
  Future<Map<String, Object?>?> initialOpened() async => initialPayload;

  @override
  Stream<Map<String, Object?>> foreground() => _foreground.stream;

  void emitOpened(Map<String, Object?> data) => _opened.add(data);

  Future<void> dispose() async {
    await _tokenRefreshes.close();
    await _opened.close();
    await _foreground.close();
  }
}

class _NoopClipboardProbe extends ClipboardProbe {
  const _NoopClipboardProbe();

  @override
  Future<int?> changeCount() async => null;

  @override
  Future<bool?> hasProbableWebURL() async => false;
}

class _DelayedAuthStore extends AuthStore {
  _DelayedAuthStore(this._completer);

  final Completer<AuthSession?> _completer;

  @override
  Future<AuthSession?> read() => _completer.future;

  @override
  Future<void> write(AuthSession value) async {}

  @override
  Future<void> clear() async {}
}

class _RecordingPost {
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  Future<bool> call(String url, Map<String, Object?> body) async {
    calls.add(body);
    return true;
  }
}

GoRouter _testRouter() => GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/feed',
  routes: <RouteBase>[
    GoRoute(
      path: '/feed',
      builder: (context, state) => const Scaffold(body: Text('feed')),
    ),
    GoRoute(
      path: '/topic/:id',
      builder: (context, state) {
        final id = state.pathParameters['id'] ?? '';
        final floor = state.uri.queryParameters['floor'] ?? '';
        return Scaffold(body: Text('topic:$id:floor:$floor'));
      },
    ),
  ],
);

void main() {
  final events = <({String event, Map<String, Object?> params})>[];

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    events.clear();
    Mv2Analytics.sink = (event, params) =>
        events.add((event: event, params: Map.of(params)));
  });

  tearDown(() {
    Mv2Analytics.sink = null;
  });

  testWidgets(
    'cold-start initialOpened() emits push_open + topic_open and navigates to /topic/1241200?floor=20',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final gateway = _TestPushGateway(
        initialPayload: const <String, Object?>{
          'topicId': '1241200',
          'link': 'https://www.v2ex.com/t/1241200#reply20',
        },
      );
      final post = _RecordingPost();
      final pushService = Mv2PushService(
        pushGateway: gateway,
        post: post.call,
      );
      final router = _testRouter();
      final container = ProviderContainer(
        overrides: [
          v2exApiProvider.overrideWithValue(fixtureApi()),
          authStoreProvider.overrideWithValue(
            _DelayedAuthStore(Completer<AuthSession?>()..complete(null)),
          ),
          httpClientProvider.overrideWithValue(
            Mv2HttpClient(Dio(), CookieJar()),
          ),
          clipboardProbeProvider.overrideWithValue(const _NoopClipboardProbe()),
          pushGatewayProvider.overrideWithValue(gateway),
          pushServiceProvider.overrideWithValue(pushService),
          routerProvider.overrideWithValue(router),
        ],
      );
      addTearDown(() async {
        await gateway.dispose();
        router.dispose();
        container.dispose();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => Mv2DeepLinkListener(child: child!),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/topic/1241200',
      );
      expect(find.text('topic:1241200:floor:20'), findsOneWidget);

      final pushOpens = events.where((e) => e.event == Mv2Events.pushOpen);
      final topicOpens = events.where((e) => e.event == Mv2Events.topicOpen);
      expect(pushOpens, hasLength(1));
      expect(pushOpens.single.params['topic_id'], 1241200);
      expect(topicOpens, hasLength(1));
      expect(topicOpens.single.params['topic_id'], 1241200);
      expect(topicOpens.single.params['source'], 'push');
    },
  );

  testWidgets(
    'cold-start initialOpened() arriving before rootNavigatorKey attaches defers navigation post-frame',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final gateway = _TestPushGateway(
        initialPayload: const <String, Object?>{
          'topicId': '1241200',
          'link': 'https://www.v2ex.com/t/1241200#reply20',
        },
      );
      final pushService = Mv2PushService(
        pushGateway: gateway,
        post: _RecordingPost().call,
      );
      final router = _testRouter();
      final container = ProviderContainer(
        overrides: [
          v2exApiProvider.overrideWithValue(fixtureApi()),
          authStoreProvider.overrideWithValue(
            _DelayedAuthStore(Completer<AuthSession?>()..complete(null)),
          ),
          httpClientProvider.overrideWithValue(
            Mv2HttpClient(Dio(), CookieJar()),
          ),
          clipboardProbeProvider.overrideWithValue(const _NoopClipboardProbe()),
          pushGatewayProvider.overrideWithValue(gateway),
          pushServiceProvider.overrideWithValue(pushService),
          routerProvider.overrideWithValue(router),
        ],
      );
      addTearDown(() async {
        await gateway.dispose();
        router.dispose();
        container.dispose();
      });

      final attachRouter = ValueNotifier<bool>(false);
      addTearDown(attachRouter.dispose);

      // Frame 0: Mv2DeepLinkListener mounts before MaterialApp.router attaches
      // rootNavigatorKey, so rootNavigatorKey.currentState is null when
      // initialOpened() resolves.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Mv2DeepLinkListener(
            child: ValueListenableBuilder<bool>(
              valueListenable: attachRouter,
              builder: (context, mountedRouter, _) {
                if (!mountedRouter) {
                  return const Directionality(
                    textDirection: TextDirection.ltr,
                    child: SizedBox.shrink(),
                  );
                }
                return MaterialApp.router(routerConfig: router);
              },
            ),
          ),
        ),
      );
      // Let push.start() complete while rootNavigatorKey.currentState == null,
      // then attach MaterialApp.router so the post-frame callback navigates.
      attachRouter.value = true;
      await tester.pump();
      await tester.pump();

      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/topic/1241200',
      );
      expect(find.text('topic:1241200:floor:20'), findsOneWidget);
      expect(
        events.where((e) => e.event == Mv2Events.pushOpen).single.params['topic_id'],
        1241200,
      );
      expect(
        events.where((e) => e.event == Mv2Events.topicOpen).single.params['source'],
        'push',
      );
    },
  );

  testWidgets(
    'warm opened() payload emits push_open + topic_open and navigates',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final gateway = _TestPushGateway();
      final pushService = Mv2PushService(
        pushGateway: gateway,
        post: _RecordingPost().call,
      );
      final router = _testRouter();
      final container = ProviderContainer(
        overrides: [
          v2exApiProvider.overrideWithValue(fixtureApi()),
          authStoreProvider.overrideWithValue(
            _DelayedAuthStore(Completer<AuthSession?>()..complete(null)),
          ),
          httpClientProvider.overrideWithValue(
            Mv2HttpClient(Dio(), CookieJar()),
          ),
          clipboardProbeProvider.overrideWithValue(const _NoopClipboardProbe()),
          pushGatewayProvider.overrideWithValue(gateway),
          pushServiceProvider.overrideWithValue(pushService),
          routerProvider.overrideWithValue(router),
        ],
      );
      addTearDown(() async {
        await gateway.dispose();
        router.dispose();
        container.dispose();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => Mv2DeepLinkListener(child: child!),
          ),
        ),
      );
      await tester.pump();

      gateway.emitOpened(const <String, Object?>{
        'topicId': '987654',
        'link': 'https://www.v2ex.com/t/987654#reply7',
      });
      await tester.pump();
      await tester.pump();

      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/topic/987654',
      );
      expect(find.text('topic:987654:floor:7'), findsOneWidget);

      final pushOpen = events.where((e) => e.event == Mv2Events.pushOpen).single;
      final topicOpen =
          events.where((e) => e.event == Mv2Events.topicOpen).single;
      expect(pushOpen.params['topic_id'], 987654);
      expect(topicOpen.params['topic_id'], 987654);
      expect(topicOpen.params['source'], 'push');
    },
  );

  testWidgets(
    'cold-start auth load race registers only when cached feedUrl exists',
    (tester) async {
      const realFeed =
          'https://www.v2ex.com/n/01fd931034463e01e146d5adada62de86926702d.xml';

      Future<_RecordingPost> runAuthRace({String? cachedFeed, bool logout = false}) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'mv2.push.feedUrl': ?cachedFeed,
        });
        events.clear();
        final authCompleter = Completer<AuthSession?>();
        final gateway = _TestPushGateway();
        final post = _RecordingPost();
        final pushService = Mv2PushService(
          pushGateway: gateway,
          post: post.call,
        );
        final router = _testRouter();
        final container = ProviderContainer(
          overrides: [
            v2exApiProvider.overrideWithValue(fixtureApi()),
            authStoreProvider.overrideWithValue(
              _DelayedAuthStore(authCompleter),
            ),
            httpClientProvider.overrideWithValue(
              Mv2HttpClient(Dio(), CookieJar()),
            ),
            clipboardProbeProvider.overrideWithValue(
              const _NoopClipboardProbe(),
            ),
            pushGatewayProvider.overrideWithValue(gateway),
            pushServiceProvider.overrideWithValue(pushService),
            routerProvider.overrideWithValue(router),
          ],
        );
        addTearDown(() async {
          await gateway.dispose();
          router.dispose();
          container.dispose();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            key: UniqueKey(),
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              builder: (context, child) => Mv2DeepLinkListener(child: child!),
            ),
          ),
        );
        // push.start() completes while authControllerProvider is still loading.
        await tester.pump();
        expect(post.calls, isEmpty);

        // Auth finishes loading signed-in session after push.start().
        authCompleter.complete(
          const AuthSession(user: V2User(username: 'rwecho', id: 94728)),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();

        if (logout) {
          await container.read(authControllerProvider.notifier).signOut();
          await tester.pump();
          await tester.pump();
          expect(await pushService.cachedFeedUrl(), isNull);
        }

        // Unmount before next run so rootNavigatorKey and listener state reset.
        await tester.pumpWidget(const SizedBox.shrink());
        return post;
      }

      // Without cached feedUrl: no /register POST and no no_feed_url noise.
      final withoutFeed = await runAuthRace();
      expect(withoutFeed.calls, isEmpty);
      expect(events.where((e) => e.event == Mv2Events.pushRegister), isEmpty);

      // With cached feedUrl: /register POST runs once auth finishes loading.
      final withFeed = await runAuthRace(cachedFeed: realFeed);
      expect(withFeed.calls, hasLength(1));
      expect(withFeed.calls.single['feedUrl'], realFeed);

      final signedOut = await runAuthRace(cachedFeed: realFeed, logout: true);
      expect(signedOut.calls, hasLength(2));
      expect(signedOut.calls.last, {'fcmToken': 'fcm-tok-1'});
    },
  );
}
