import 'dart:async';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/core/data/home_tab.dart';
import 'package:mv2/core/data/v2ex_api.dart';
import 'package:mv2/shared/models/login_form.dart';
import 'package:mv2/core/data/v2ex_providers.dart';
import 'package:mv2/core/errors/failures.dart';
import 'package:mv2/core/network/mv2_http_client.dart';
import 'package:mv2/core/network/v2ex_endpoints.dart';
import 'package:mv2/core/telemetry/mv2_analytics.dart';
import 'package:mv2/core/telemetry/mv2_events.dart';
import 'package:mv2/features/auth/application/auth_controller.dart';
import 'package:mv2/features/auth/data/auth_store.dart';
import 'package:mv2/features/auth/domain/auth_session.dart';
import 'package:mv2/shared/models/account_info.dart';
import 'package:mv2/shared/models/daily_mission.dart';
import 'package:mv2/shared/models/models.dart';
import 'package:mv2/shared/models/notification_page.dart';
import 'package:mv2/shared/models/publish_form.dart';
import 'package:mv2/shared/models/topic_detail.dart';
import 'package:mv2/shared/models/write_result.dart';

/// In-memory `AuthStore` so the controller can be exercised without the
/// keychain (`FlutterSecureStorage` has no test implementation).
class _MemoryAuthStore extends AuthStore {
  _MemoryAuthStore([this.session]);

  AuthSession? session;
  Completer<void>? clearGate;
  Completer<void>? writeGate;

  @override
  Future<AuthSession?> read() async => session;

  @override
  Future<void> write(AuthSession value) async {
    await writeGate?.future;
    session = value;
  }

  @override
  Future<void> clear() async {
    await clearGate?.future;
    session = null;
  }
}

class _ControlledCookieJar implements CookieJar {
  final CookieJar _inner = CookieJar();
  final List<String> savedCookieNames = <String>[];
  Completer<void>? deleteAllGate;
  Completer<void>? saveGate;

  @override
  bool get ignoreExpires => _inner.ignoreExpires;

  @override
  Future<void> saveFromResponse(Uri uri, List<Cookie> cookies) async {
    savedCookieNames.addAll(cookies.map((c) => c.name));
    await saveGate?.future;
    await _inner.saveFromResponse(uri, cookies);
  }

  @override
  Future<List<Cookie>> loadForRequest(Uri uri) => _inner.loadForRequest(uri);

  @override
  Future<void> deleteAll() async {
    await deleteAllGate?.future;
    await _inner.deleteAll();
  }

  @override
  Future<void> delete(Uri uri, [bool withDomainSharedCookie = false]) =>
      _inner.delete(uri, withDomainSharedCookie);
}

/// Minimal `V2exApi` stub: only the account endpoints are meaningful, every
/// other method fails loudly if a test reaches it.
class _FakeApi implements V2exApi {
  V2AccountInfo? account;
  Object? error;
  int currentUserCalls = 0;
  final List<Completer<V2AccountInfo?>> currentUserQueue =
      <Completer<V2AccountInfo?>>[];

  @override
  Future<V2LoginForm?> loginForm() async => null;

  @override
  Future<List<int>> captchaImage(String captchaPath, {String? once}) async =>
      const <int>[];

  @override
  Future<V2LoginResult> login({
    required V2LoginForm form,
    required String username,
    required String password,
    required String captcha,
  }) async => const V2LoginResult(success: false);

  @override
  Future<V2LoginResult> twoStep({
    required V2TwoFactorForm form,
    required String code,
  }) async => const V2LoginResult(success: false);

  @override
  Future<V2SolanaLoginResult> loginWithSolana({
    required String publicKey,
    required String signature,
    required String message,
  }) async => const V2SolanaLoginResult(success: false);

  @override
  Future<V2AccountInfo?> currentUser() async {
    currentUserCalls++;
    if (currentUserQueue.isNotEmpty) {
      return currentUserQueue.removeAt(0).future;
    }
    final failure = error;
    if (failure != null) throw failure;
    return account;
  }

  @override
  Future<V2DailyMission> dailyMission() async => const V2DailyMission();

  @override
  Future<V2DailyMission> checkIn() async => const V2DailyMission();

  @override
  Future<List<V2Topic>> feed(HomeTab tab, {PacePriority priority = PacePriority.userRead}) => throw UnimplementedError();

  
  @override
  Future<({List<V2Topic> topics, DateTime fetchedAt})?> feedCached(HomeTab tab, {required Duration maxAge}) => throw UnimplementedError();

  @override
  Future<List<V2XnaEntry>> xna() => throw UnimplementedError();

  @override
  Future<V2TopicDetail> topicDetail(int topicId, {int page = 1}) =>
      throw UnimplementedError();

  @override
  Future<({List<V2Topic> topics, V2Pagination pagination})> recent(
    int page,
  ) async => (
    topics: const <V2Topic>[],
    pagination: V2Pagination(current: page, maximum: page),
  );

  @override
  Future<V2NodePage> nodePage(String nodeName, {int page = 1}) =>
      throw UnimplementedError();

  @override
  Future<List<V2Node>> nodes() => throw UnimplementedError();

  @override
  Future<NotificationPage> notifications({int page = 1}) =>
      throw UnimplementedError();

  @override
  Future<V2Profile?> member(String username) => throw UnimplementedError();

  @override
  Future<List<V2Topic>> searchTopics(
    String query, {
    int from = 0,
    String sort = 'sumup',
  }) => throw UnimplementedError();

  @override
  Future<List<V2User>> searchUsers(String query) => throw UnimplementedError();

  @override
  Future<V2TopicForm> topicForm({String? node}) => throw UnimplementedError();

  @override
  Future<V2PublishResult> publishTopic({
    required V2TopicForm form,
    required String nodeName,
    required String title,
    required String content,
  }) => throw UnimplementedError();

  @override
  Future<V2WriteResult> replyToTopic(
    int topicId,
    String content,
    String once,
  ) => throw UnimplementedError();

  @override
  Future<V2WriteResult> thankTopic(int topicId, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> thankReply(String replyId, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> favoriteTopic(int topicId, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> unfavoriteTopic(int topicId, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> ignoreTopic(int topicId, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> unignoreTopic(int topicId, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> ignoreReply(String replyId, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> appendTopic(int topicId, String content, String once) =>
      throw UnimplementedError();

  @override
  Future<V2WriteResult> ignoreNode(String nodeId, String once) =>
      throw UnimplementedError();
}

V2AccountInfo _accountInfo() => const V2AccountInfo(
  user: V2User(
    username: 'rwecho',
    id: 94728,
    avatarUrl: 'https://cdn.v2ex.com/avatar/a1b2/c3d4/94728_large.png',
  ),
  notifications: '3',
  moneyGold: '9.6',
  moneySilver: '120',
  moneyBronze: '0',
);

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.responder);

  final FutureOr<ResponseBody> Function(RequestOptions options) responder;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => responder(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _htmlResponse(
  String body, {
  int status = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    body,
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['text/html; charset=utf-8'],
      ...?headers,
    },
  );
}

Mv2HttpClient _httpClientFor(
  _StubHttpAdapter adapter, {
  CookieJar? jar,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: V2exEndpoints.baseUrl,
      followRedirects: false,
      validateStatus: (status) => status != null && status < 400,
    ),
  )..httpClientAdapter = adapter;
  return Mv2HttpClient(
    dio,
    jar ?? CookieJar(),
    minInterval: Duration.zero,
  );
}

AuthSession _storedSession() => const AuthSession(
  user: V2User(username: 'rwecho', id: 94728),
  signedInAt: null,
);

ProviderContainer _container({
  required _MemoryAuthStore store,
  required V2exApi api,
  CookieJar? cookieJar,
  Mv2HttpClient? httpClient,
}) {
  return ProviderContainer.test(
    overrides: [
      authStoreProvider.overrideWithValue(store),
      v2exApiProvider.overrideWithValue(api),
      // An in-memory jar keeps `signOut`/`seedCookie` off the keychain.
      httpClientProvider.overrideWithValue(
        httpClient ?? Mv2HttpClient(Dio(), cookieJar ?? CookieJar()),
      ),
    ],
  );
}

void main() {
  final loggedEvents = <({String event, Map<String, Object?> params})>[];

  setUp(() {
    loggedEvents.clear();
    Mv2Analytics.sink = (event, params) =>
        loggedEvents.add((event: event, params: Map.of(params)));
  });

  tearDown(() {
    Mv2Analytics.sink = null;
  });

  List<({String event, Map<String, Object?> params})> logoutEvents() =>
      loggedEvents.where((e) => e.event == Mv2Events.logout).toList();
  group('AuthSession storage', () {
    test('round-trips user, member id, avatar and timestamp', () {
      final session = AuthSession(
        user: const V2User(
          username: 'rwecho',
          id: 94728,
          avatarUrl: 'https://cdn.v2ex.com/avatar/a1b2/c3d4/94728_large.png',
        ),
        signedInAt: DateTime.parse('2026-09-11T08:00:00.000Z'),
      );

      final restored = AuthSession.fromStorage(session.toStorage());

      expect(restored, isNotNull);
      expect(restored!.username, 'rwecho');
      expect(restored.memberId, 94728);
      expect(
        restored.user!.avatarUrl,
        'https://cdn.v2ex.com/avatar/a1b2/c3d4/94728_large.png',
      );
      expect(restored.signedInAt, DateTime.parse('2026-09-11T08:00:00.000Z'));
      expect(restored.isSignedIn, isTrue);
    });

    test('an empty or username-less map restores to null', () {
      expect(AuthSession.fromStorage(const <String, String?>{}), isNull);
      expect(
        AuthSession.fromStorage(const <String, String?>{'username': ''}),
        isNull,
      );
    });
  });

  group('AuthController', () {
    test('starts signed out when storage is empty', () async {
      final container = _container(store: _MemoryAuthStore(), api: _FakeApi());

      final session = await container.read(authControllerProvider.future);

      expect(session.isSignedIn, isFalse);
      expect(container.read(isSignedInProvider), isFalse);
      expect(container.read(currentUsernameProvider), isNull);
    });

    test('signInWithCookies seeds cookies, validates and persists', () async {
      final store = _MemoryAuthStore();
      final api = _FakeApi()..account = _accountInfo();
      final container = _container(store: store, api: api);

      await container.read(authControllerProvider.future);
      await container.read(authControllerProvider.notifier).signInWithCookies(
        <Cookie>[Cookie('A2', 'session-token')],
      );

      final session = container.read(authControllerProvider).value!;
      expect(session.isSignedIn, isTrue);
      expect(session.username, 'rwecho');
      expect(session.memberId, 94728);
      expect(session.notifications, '3');
      expect(container.read(currentUsernameProvider), 'rwecho');
      expect(store.session?.username, 'rwecho');
    });

    test('sign out is persisted after a slow account write', () async {
      final store = _MemoryAuthStore(_storedSession())
        ..writeGate = Completer<void>();
      final c = _container(
        store: store,
        api: _FakeApi()..account = _accountInfo(),
      );
      await c.read(authControllerProvider.future);
      final controller = c.read(authControllerProvider.notifier);
      final refreshing = controller.refreshAccount();
      await Future<void>.delayed(Duration.zero);
      final signingOut = controller.signOut();
      await Future<void>.delayed(Duration.zero);
      store.writeGate!.complete();
      await Future.wait([refreshing, signingOut]);
      expect(store.session, isNull);
      expect(c.read(isSignedInProvider), isFalse);
    });

    test('currentUser() == null signs out as sessionExpired', () async {
      final store = _MemoryAuthStore(_storedSession());
      final api = _FakeApi()..account = null;
      final container = _container(store: store, api: api);

      await container.read(authControllerProvider.future);
      expect(container.read(isSignedInProvider), isTrue);

      await container.read(authControllerProvider.notifier).refreshAccount();

      expect(container.read(isSignedInProvider), isFalse);
      expect(store.session, isNull);
      expect(
        container.read(authControllerProvider.notifier).lastSignOutReason,
        SignOutReason.sessionExpired,
      );
    });

    test('signOut() clears the persisted session (user initiated)', () async {
      final store = _MemoryAuthStore(_storedSession());
      final api = _FakeApi()..account = _accountInfo();
      final container = _container(store: store, api: api);

      await container.read(authControllerProvider.future);
      final controller = container.read(authControllerProvider.notifier);

      await controller.signOut();

      expect(container.read(isSignedInProvider), isFalse);
      expect(store.session, isNull);
      expect(controller.lastSignOutReason, SignOutReason.userInitiated);
    });

    test('a transient network error keeps an existing session', () async {
      final store = _MemoryAuthStore(_storedSession());
      final api = _FakeApi()..error = const NetworkFailure();
      final container = _container(store: store, api: api);

      await container.read(authControllerProvider.future);
      expect(container.read(isSignedInProvider), isTrue);

      await container.read(authControllerProvider.notifier).refreshAccount();

      final state = container.read(authControllerProvider);
      expect(state.hasError, isFalse);
      expect(state.value!.isSignedIn, isTrue);
      expect(store.session, isNotNull);
      expect(
        container.read(authControllerProvider.notifier).lastSignOutReason,
        isNull,
      );
      expect(logoutEvents(), isEmpty);
    });

    test(
      'refreshAccount() preserves signed-in session and cookies on 302 redirect or Cloudflare 200 challenge',
      () async {
        for (final responder in <ResponseBody Function(RequestOptions)>[
          (_) => _htmlResponse(
            '',
            status: 302,
            headers: <String, List<String>>{
              'location': <String>['/signin'],
            },
          ),
          (_) => _htmlResponse(
            '<html><head><title>Just a moment...</title></head>'
            '<body><div id="cf-chl-widget"></div></body></html>',
            status: 200,
          ),
        ]) {
          loggedEvents.clear();
          final jar = CookieJar();
          final httpClient = _httpClientFor(_StubHttpAdapter(responder), jar: jar);
          await httpClient.seedCookie(
            'https://www.v2ex.com/',
            Cookie('A2', 'session-token'),
          );
          final store = _MemoryAuthStore(_storedSession());
          final api = RemoteV2exApi(httpClient);
          final container = _container(
            store: store,
            api: api,
            httpClient: httpClient,
          );

          await container.read(authControllerProvider.future);
          await container
              .read(authControllerProvider.notifier)
              .refreshAccount();

          final state = container.read(authControllerProvider);
          expect(state.hasError, isFalse);
          expect(state.value!.isSignedIn, isTrue);
          expect(store.session, isNotNull);
          expect(
            container.read(authControllerProvider.notifier).lastSignOutReason,
            isNull,
          );
          expect(
            await jar.loadForRequest(Uri.parse('https://www.v2ex.com/')),
            isNotEmpty,
          );
          expect(logoutEvents(), isEmpty);
        }
      },
    );

    test(
      'refreshAccount() while already signed out does not log logout or set sessionExpired',
      () async {
        final store = _MemoryAuthStore();
        final api = _FakeApi()..account = null;
        final container = _container(store: store, api: api);

        await container.read(authControllerProvider.future);
        expect(container.read(isSignedInProvider), isFalse);

        await container.read(authControllerProvider.notifier).refreshAccount();

        expect(container.read(isSignedInProvider), isFalse);
        expect(
          container.read(authControllerProvider.notifier).lastSignOutReason,
          isNull,
        );
        expect(logoutEvents(), isEmpty);
      },
    );

    test(
      'signInWithCookies() when currentUser() returns null does not log logout',
      () async {
        final store = _MemoryAuthStore();
        final api = _FakeApi()..account = null;
        final container = _container(store: store, api: api);

        await container.read(authControllerProvider.future);
        await container
            .read(authControllerProvider.notifier)
            .signInWithCookies(<Cookie>[Cookie('A2', 'half-baked')]);

        expect(container.read(isSignedInProvider), isFalse);
        expect(
          container.read(authControllerProvider.notifier).lastSignOutReason,
          isNull,
        );
        expect(logoutEvents(), isEmpty);
      },
    );

    test(
      'handleAuthFailure() preserves session when currentUser() is valid or throws, and only signs out when confirmed null',
      () async {
        final jar = CookieJar();
        final store = _MemoryAuthStore(_storedSession());
        final api = _FakeApi()..account = _accountInfo();
        final container = _container(store: store, api: api, cookieJar: jar);
        await container
            .read(httpClientProvider)
            .seedCookie('https://www.v2ex.com/', Cookie('A2', 'session-token'));

        await container.read(authControllerProvider.future);
        final controller = container.read(authControllerProvider.notifier);

        // 1. Valid account -> preserves session & cookies, no logout event.
        await controller.handleAuthFailure();
        expect(container.read(isSignedInProvider), isTrue);
        expect(store.session, isNotNull);
        expect(
          await jar.loadForRequest(Uri.parse('https://www.v2ex.com/')),
          isNotEmpty,
        );
        expect(logoutEvents(), isEmpty);

        // 2. Transient/challenge/parse failure -> preserves session & cookies.
        api
          ..account = null
          ..error = const ParseFailure('challenge page');
        await controller.handleAuthFailure();
        expect(container.read(isSignedInProvider), isTrue);
        expect(store.session, isNotNull);
        expect(
          await jar.loadForRequest(Uri.parse('https://www.v2ex.com/')),
          isNotEmpty,
        );
        expect(logoutEvents(), isEmpty);

        // 3. Confirmed signed out (currentUser() == null) -> clears & logs once.
        api
          ..error = null
          ..account = null;
        await controller.handleAuthFailure();
        expect(container.read(isSignedInProvider), isFalse);
        expect(store.session, isNull);
        expect(
          await jar.loadForRequest(Uri.parse('https://www.v2ex.com/')),
          isEmpty,
        );
        expect(controller.lastSignOutReason, SignOutReason.sessionExpired);
        expect(logoutEvents(), hasLength(1));
        expect(logoutEvents().single.params, {'reason': 'sessionExpired'});
      },
    );

    test(
      'signOut() clears cookies, store, and logs logout once only when signed in',
      () async {
        final jar = CookieJar();
        final store = _MemoryAuthStore(_storedSession());
        final api = _FakeApi()..account = _accountInfo();
        final container = _container(store: store, api: api, cookieJar: jar);
        await container
            .read(httpClientProvider)
            .seedCookie('https://www.v2ex.com/', Cookie('A2', 'session-token'));

        await container.read(authControllerProvider.future);
        final controller = container.read(authControllerProvider.notifier);

        await controller.signOut();

        expect(container.read(isSignedInProvider), isFalse);
        expect(store.session, isNull);
        expect(
          await jar.loadForRequest(Uri.parse('https://www.v2ex.com/')),
          isEmpty,
        );
        expect(controller.lastSignOutReason, SignOutReason.userInitiated);
        expect(logoutEvents(), hasLength(1));
        expect(logoutEvents().single.params, {'reason': 'userInitiated'});

        // Repeating signOut() while already signed out must not double-log.
        await controller.signOut();
        expect(logoutEvents(), hasLength(1));
      },
    );

    test(
      'concurrent signOut() + handleAuthFailure() / second signOut() logs logout once and preserves userInitiated',
      () async {
        // Case A: suspended on clearCookies()
        {
          loggedEvents.clear();
          final jar = _ControlledCookieJar()..deleteAllGate = Completer<void>();
          final store = _MemoryAuthStore(_storedSession());
          final api = _FakeApi()..account = null;
          final container = _container(
            store: store,
            api: api,
            cookieJar: jar,
          );

          await container.read(authControllerProvider.future);
          final controller = container.read(authControllerProvider.notifier);

          final firstSignOut = controller.signOut(
            reason: SignOutReason.userInitiated,
          );
          await pumpEventQueue();

          await controller.handleAuthFailure();
          final secondSignOut = controller.signOut(
            reason: SignOutReason.sessionExpired,
          );

          jar.deleteAllGate!.complete();
          await Future.wait(<Future<void>>[firstSignOut, secondSignOut]);

          expect(container.read(isSignedInProvider), isFalse);
          expect(store.session, isNull);
          expect(api.currentUserCalls, 0);
          expect(controller.lastSignOutReason, SignOutReason.userInitiated);
          expect(logoutEvents(), hasLength(1));
          expect(logoutEvents().single.params, {'reason': 'userInitiated'});
        }

        // Case B: suspended on AuthStore.clear()
        {
          loggedEvents.clear();
          final jar = _ControlledCookieJar();
          final store = _MemoryAuthStore(_storedSession())
            ..clearGate = Completer<void>();
          final api = _FakeApi()..account = null;
          final container = _container(
            store: store,
            api: api,
            cookieJar: jar,
          );

          await container.read(authControllerProvider.future);
          final controller = container.read(authControllerProvider.notifier);

          final firstSignOut = controller.signOut(
            reason: SignOutReason.userInitiated,
          );
          await pumpEventQueue();

          await controller.handleAuthFailure();
          final secondSignOut = controller.signOut(
            reason: SignOutReason.sessionExpired,
          );

          store.clearGate!.complete();
          await Future.wait(<Future<void>>[firstSignOut, secondSignOut]);

          expect(container.read(isSignedInProvider), isFalse);
          expect(store.session, isNull);
          expect(api.currentUserCalls, 0);
          expect(controller.lastSignOutReason, SignOutReason.userInitiated);
          expect(logoutEvents(), hasLength(1));
          expect(logoutEvents().single.params, {'reason': 'userInitiated'});
        }
      },
    );

    test(
      '_refreshInFlight single-flight is not clobbered across _authEpoch transitions',
      () async {
        final c1 = Completer<V2AccountInfo?>();
        final c2 = Completer<V2AccountInfo?>();
        final store = _MemoryAuthStore(_storedSession());
        final api = _FakeApi()..currentUserQueue.addAll(<Completer<V2AccountInfo?>>[c1, c2]);
        final container = _container(store: store, api: api);

        await container.read(authControllerProvider.future);
        final controller = container.read(authControllerProvider.notifier);

        // Refresh #1 starts and suspends on c1.
        final refresh1 = controller.refreshAccount();
        expect(api.currentUserCalls, 1);

        // signOut increments _authEpoch and resets _refreshInFlight.
        await controller.signOut();

        // Refresh #2 starts in the new epoch and suspends on c2.
        final refresh2 = controller.refreshAccount();
        expect(api.currentUserCalls, 2);

        // Resolving stale #1 must NOT null out #2's _refreshInFlight.
        c1.complete(_accountInfo());
        await refresh1;

        // Refresh #3 while #2 is still suspended must coalesce with #2.
        final refresh3 = controller.refreshAccount();
        expect(api.currentUserCalls, 2);
        expect(identical(refresh3, refresh2), isTrue);

        c2.complete(null);
        await Future.wait(<Future<void>>[refresh2, refresh3]);
        expect(api.currentUserCalls, 2);
        expect(container.read(isSignedInProvider), isFalse);
      },
    );

    test(
      'signInWithCookies + interleaved signOut() cancels remaining cookies without calling currentUser() or double logout',
      () async {
        final jar = _ControlledCookieJar()..saveGate = Completer<void>();
        final store = _MemoryAuthStore();
        final api = _FakeApi()..account = _accountInfo();
        final container = _container(store: store, api: api, cookieJar: jar);

        await container.read(authControllerProvider.future);
        final controller = container.read(authControllerProvider.notifier);

        final signingIn = controller.signInWithCookies(<Cookie>[
          Cookie('A2', 'tok-a'),
          Cookie('PB3_SESSION', 'tok-b'),
        ]);
        await pumpEventQueue();
        expect(jar.savedCookieNames, <String>['A2']);

        // Interleave signOut() while seedCookie is suspended on the first cookie.
        final signingOut = controller.signOut();
        jar.saveGate!.complete();

        await Future.wait(<Future<void>>[signingIn, signingOut]);

        expect(jar.savedCookieNames, <String>['A2']);
        expect(api.currentUserCalls, 0);
        expect(container.read(isSignedInProvider), isFalse);
        expect(store.session, isNull);
        expect(logoutEvents(), isEmpty);
      },
    );
  });

  group('RemoteV2exApi.currentUser', () {
    test('throws on 302 redirect and Cloudflare challenge 200', () async {
      final redirectApi = RemoteV2exApi(
        _httpClientFor(
          _StubHttpAdapter(
            (_) => _htmlResponse(
              '',
              status: 302,
              headers: <String, List<String>>{
                'location': <String>['/signin'],
              },
            ),
          ),
        ),
      );
      await expectLater(redirectApi.currentUser(), throwsA(isA<ServerFailure>()));

      final challengeApi = RemoteV2exApi(
        _httpClientFor(
          _StubHttpAdapter(
            (_) => _htmlResponse(
              '<html><head><title>Just a moment...</title></head>'
              '<body><div id="cf-chl-widget"></div></body></html>',
            ),
          ),
        ),
      );
      await expectLater(challengeApi.currentUser(), throwsA(isA<ParseFailure>()));
    });

    test('returns null only when #Rightbar confirms signed-out state', () async {
      final signedOutApi = RemoteV2exApi(
        _httpClientFor(
          _StubHttpAdapter(
            (_) => _htmlResponse(
              '<html><body><div id="Rightbar"><div class="box">'
              '已注册用户请 <a href="/signin">登录</a>'
              '</div></div></body></html>',
            ),
          ),
        ),
      );
      expect(await signedOutApi.currentUser(), isNull);
    });
  });
}
