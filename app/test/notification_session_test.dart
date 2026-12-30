import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/app/session_cache_refresh.dart';
import 'package:mv2/core/data/v2ex_providers.dart';
import 'package:mv2/core/native/widget_sync.dart';
import 'package:mv2/core/push/push_providers.dart';
import 'package:mv2/core/push/push_service.dart';
import 'package:mv2/features/auth/application/auth_controller.dart';
import 'package:mv2/features/auth/domain/auth_session.dart';
import 'package:mv2/features/notifications/application/notifications_providers.dart';
import 'package:mv2/shared/models/models.dart';
import 'package:mv2/shared/models/notification_page.dart';
import 'package:mv2/shared/models/topic_detail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'push_service_test.dart' show FakePushGateway, RecordingPost;
import 'support/fixture_api.dart';

class _Auth extends AuthController {
  @override
  Future<AuthSession> build() async => const AuthSession.signedOut();
  void switchTo(String? name) {
    state = AsyncData(
      name == null
          ? const AuthSession.signedOut()
          : AuthSession(user: V2User(username: name)),
    );
  }

  @override
  Future<void> refreshAccount() async {}
}

class _Api extends FixtureV2exApi {
  _Api() : super(latency: Duration.zero);
  int requests = 0;
  String owner = 'a';
  Completer<void>? gate;
  @override
  Future<NotificationPage> notifications({int page = 1}) async {
    requests++;
    final name = owner;
    await gate?.future;
    return NotificationPage(
      pagination: V2Pagination(current: page, maximum: 2),
      feedUrl: 'https://www.v2ex.com/n/$name.xml',
      groups: [
        V2NotificationGroup(
          title: '今天',
          items: [
            V2Notification(
              id: name,
              kind: NotificationKind.reply,
              actor: V2User(username: name),
              timeLabel: '刚刚',
              quote: name,
              sourceTitle: name,
              topicId: 1,
            ),
          ],
        ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late _Auth auth;
  late _Api api;
  late RecordingPost post;
  NotificationsState read() => container.read(notificationsControllerProvider);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    auth = _Auth();
    api = _Api();
    post = RecordingPost();
    final gateway = FakePushGateway();
    final push = Mv2PushService(pushGateway: gateway, post: post.call);
    container = ProviderContainer.test(
      overrides: [
        authControllerProvider.overrideWith(() => auth),
        v2exApiProvider.overrideWithValue(api),
        pushServiceProvider.overrideWithValue(push),
      ],
    );
    addTearDown(gateway.dispose);
    addTearDown(push.dispose);
    container.listen(sessionCacheRefreshProvider, (_, _) {});
    container.listen(widgetSyncProvider, (_, _) {});
    await container.read(authControllerProvider.future);
  });

  test(
    'open notification list follows login, logout and a second login',
    () async {
      container.listen(notificationsControllerProvider, (_, _) {});
      await pumpEventQueue();
      expect(read().isSignedOut, isTrue);
      expect(api.requests, 0);
      auth.switchTo('a');
      await pumpEventQueue();
      expect(read().groups.single.items.single.id, 'a');
      auth.switchTo(null);
      expect(read().groups, isEmpty);
      expect(read().isSignedOut, isTrue);
      api.owner = 'b';
      auth.switchTo('b');
      await pumpEventQueue();
      expect(read().groups.single.items.single.id, 'b');
    },
  );

  test(
    'late first page cannot overwrite another account or enqueue its feed',
    () async {
      auth.switchTo('a');
      final late = api.gate = Completer<void>();
      container.listen(notificationsControllerProvider, (_, _) {});
      await pumpEventQueue();
      api.gate = null;
      api.owner = 'b';
      auth.switchTo('b');
      await pumpEventQueue();
      late.complete();
      await pumpEventQueue();
      expect(read().groups.single.items.single.id, 'b');
      expect(container.read(widgetPreviewProvider)?.items.single.id, 'b');
      expect(post.calls.single['feedUrl'], endsWith('/b.xml'));
    },
  );

  test('a delayed next page cannot append to another account', () async {
    auth.switchTo('a');
    container.listen(notificationsControllerProvider, (_, _) {});
    await pumpEventQueue();
    final delayed = api.gate = Completer<void>();
    final more = container
        .read(notificationsControllerProvider.notifier)
        .loadMore();
    await pumpEventQueue();
    expect(read().isLoadingMore, isTrue);
    api.gate = null;
    api.owner = 'b';
    auth.switchTo('b');
    await pumpEventQueue();
    delayed.complete();
    await more;
    expect(read().pagination.current, 1);
    expect(read().groups.single.items.single.id, 'b');
  });

  test('login away from the tab does not mark notifications read', () async {
    final sub = container.listen(notificationsControllerProvider, (_, _) {});
    await pumpEventQueue();
    sub.pause();
    auth.switchTo('a');
    await pumpEventQueue();
    expect(api.requests, 0);
    sub.resume();
    await pumpEventQueue();
    expect(api.requests, 1);
  });
}
