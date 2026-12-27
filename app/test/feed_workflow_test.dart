import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mv2/features/settings/application/settings_providers.dart';
import 'package:mv2/features/composer/application/image_picker_gateway.dart';
import 'package:mv2/features/composer/application/image_picker_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/app/app.dart';
import 'package:mv2/core/data/home_tab.dart';
import 'package:mv2/core/errors/failures.dart';
import 'package:mv2/core/errors/feedback_issue.dart';
import 'package:mv2/core/data/v2ex_providers.dart';
import 'package:mv2/core/network/mv2_http_client.dart';
import 'package:mv2/design_system/theme/mv2_theme.dart';
import 'package:mv2/features/feed/application/feed_layout.dart';
import 'package:mv2/features/feed/presentation/topic_stream.dart';
import 'package:mv2/features/library/application/reading_progress.dart';
import 'package:mv2/features/settings/presentation/feedback_page.dart';
import 'package:mv2/shared/models/models.dart';
import 'package:mv2/shared/models/topic_detail.dart';
import 'package:mv2/ui/components/topic_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixture_api.dart';

class _Screenshot implements Mv2ImagePicker {
  @override
  Future<Mv2PickedImage> pickImage() async => Mv2PickedImage(
    filename: 'test.png',
    bytes: base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
}

V2Topic _topic(int id) => V2Topic(
  id: id,
  node: const V2Node(icon: Icons.tag, key: 'test', name: '测试'),
  title: '帖子$id',
  author: const V2User(username: '作者'),
  createdAtLabel: '',
  replyCount: 12,
);

class _Pages extends FixtureV2exApi {
  _Pages() : super(latency: Duration.zero);
  final requests = <int>[];
  bool fail = false;
  @override
  Future<List<V2Topic>> feed(
    HomeTab tab, {
    PacePriority priority = PacePriority.userRead,
  }) async => List.generate(30, (i) => _topic(i + 1));
  @override
  Future<V2NodePage> nodePage(String nodeName, {int page = 1}) async {
    requests.add(page);
    if (fail) throw Exception('offline');
    return V2NodePage(
      nodeName: nodeName,
      topics: [_topic(page), _topic(page + 1), _topic(page + 1)],
      pagination: V2Pagination(current: page, maximum: 2),
    );
  }

  @override
  Future<({List<V2Topic> topics, V2Pagination pagination})> recent(
    int page,
  ) async {
    requests.add(page);
    return (
      topics: [_topic(page)],
      pagination: V2Pagination(current: page, maximum: 2),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('diagnostics report only a category, never server details', () {
    FeedbackIssue.note(const ParseFailure('private content'));
    expect(FeedbackIssue.recent, '页面解析失败');
  });

  test('layout retains order, custom nodes and launch choice, rejects corrupt layout', () {
    const layout = FeedLayout([
      FeedSection('node:test', '测试'),
      FeedSection('all', '全部'),
    ], start: 'node:test');
    final saved = FeedLayout.decode(layout.encode());
    expect(saved.sections.map((s) => s.id), ['node:test', 'all']);
    expect(saved.start, 'node:test');
    expect(
      FeedLayout.decode('{"sections":[]}').sections.length,
      HomeTab.values.length,
    );
    expect(FeedLayout.decode('broken').sections.length, HomeTab.values.length);
  });
  test(
    'reading position and last count survive a restart and history deletion',
    () async {
      final c = ProviderContainer.test();
      final marks = c.read(readingProgressProvider.notifier);
      await marks.record(2, 315, floor: 128);
      await marks.record(2, 318);
      final fresh = ProviderContainer.test();
      final next = fresh.read(readingProgressProvider.notifier);
      await next.record(3, 1);
      expect(fresh.read(readingProgressProvider)[2], (floor: 128, count: 318));
      await next.forget(2);
      expect(fresh.read(readingProgressProvider).keys, [3]);
      await next.forget();
      expect(fresh.read(readingProgressProvider), isEmpty);
    },
  );
  test(
    'feedback reads only the OS and model from the native device response',
    () async {
      const channel = MethodChannel('mv2/native');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'feedbackDevice');
        return {
          'model': 'iPhone18,3',
          'system': 'iOS 27.1',
          'name': 'personal name',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final container = ProviderContainer.test(
        overrides: [appVersionProvider.overrideWith((ref) async => '2.2.27')],
      );
      expect(
        await container.read(feedbackEnvironmentProvider.future),
        'MV2 2.2.27 · iOS 27.1 · iPhone18,3',
      );
    },
  );

  Future<void> render(WidgetTester tester, Widget child, _Pages api) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          v2exApiProvider.overrideWithValue(api),
          feedbackEnvironmentProvider.overrideWith(
            (ref) async => "MV2 2.2.27 · Android 17 · test",
          ),
        ],
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'feedback keeps diagnostics off the form for both feedback types',
    (tester) async {
      await render(tester, const FeedbackPage(), _Pages());
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('系统信息'), findsNothing);
      expect(find.textContaining('Android 17'), findsNothing);
      expect(find.textContaining('最近的错误类别'), findsNothing);
      expect(find.text('本版更新'), findsNothing);
      expect(find.text('复制反馈文字'), findsNothing);
      expect(find.textContaining('@live.com'), findsNothing);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '发送'))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), '建议');
      await tester.pump();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '发送'))
            .onPressed,
        isNotNull,
      );
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('反馈类型'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('功能建议'));
      await tester.pumpAndSettle();
      expect(find.textContaining('希望增加'), findsOneWidget);
      expect(find.textContaining('系统信息'), findsNothing);
      expect(find.textContaining('Android 17'), findsNothing);
      expect(find.textContaining('最近的错误类别'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    },
  );
  testWidgets(
    'failure to read system information blocks sending until retry succeeds',
    (tester) async {
      var available = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedbackEnvironmentProvider.overrideWith((ref) async {
              if (!available) throw StateError('missing');
              return 'MV2 2.2.27 · Android 17 · test';
            }),
          ],
          child: MaterialApp(
            theme: Mv2ThemeData.light(),
            home: const Scaffold(body: FeedbackPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '反馈内容');
      await tester.pump();
      TextButton send() =>
          tester.widget<TextButton>(find.widgetWithText(TextButton, '发送'));
      expect(send().onPressed, isNull);
      available = true;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(send().onPressed, isNotNull);
    },
  );

  testWidgets(
    'mail and clipboard fallback carry the same required version and model',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      String? mailBody;
      String? copied;
      messenger.setMockMethodCallHandler(launcher, (call) async {
        mailBody = Uri.parse(call.arguments['url'] as String)
            .queryParameters['body'];
        return false;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(launcher, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await render(tester, const FeedbackPage(), _Pages());
      await tester.enterText(find.byType(TextField), '测试 & 反馈');
      await tester.pump();
      await tester.tap(find.text('发送'));
      await tester.pumpAndSettle();
      expect(mailBody, contains('测试 & 反馈'));
      expect(mailBody, contains('MV2 2.2.27 · Android 17 · test'));
      await tester.tap(find.text('复制反馈文字'));
      await tester.pumpAndSettle();
      expect(copied, mailBody);
    },
  );

  testWidgets(
    'sharing feedback with a screenshot carries the required system line',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync('mv2-feedback-test-');
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const share = MethodChannel('dev.fluttercommunity.plus/share');
      MethodCall? shareCall;
      messenger.setMockMethodCallHandler(paths, (call) async => temp.path);
      messenger.setMockMethodCallHandler(share, (call) async {
        shareCall = call;
        return 'success';
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(share, null);
        messenger.setMockMethodCallHandler(paths, null);
        temp.deleteSync(recursive: true);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imagePickerProvider.overrideWithValue(_Screenshot()),
            feedbackEnvironmentProvider.overrideWith(
              (ref) async => 'MV2 2.2.27 · iOS 27.0 · iPhone18,3',
            ),
          ],
          child: MaterialApp(
            theme: Mv2ThemeData.light(),
            home: const Scaffold(body: FeedbackPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('截图'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '测试截图');
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('发送'));
        for (var i = 0; i < 60 && shareCall == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pumpAndSettle();
      expect(shareCall?.method, 'share');
      expect(
        shareCall!.arguments['text'],
        contains('MV2 2.2.27 · iOS 27.0 · iPhone18,3'),
      );
      expect(shareCall!.arguments['paths'], hasLength(1));
    },
  );
  testWidgets('home shows separate continue and new reply actions', (
    tester,
  ) async {
    final c = ProviderContainer.test();
    await c.read(readingProgressProvider.notifier).record(5, 10, floor: 4);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: Scaffold(body: TopicItem(topic: _topic(5))),
        ),
      ),
    );
    expect(find.text('继续读 #4'), findsOneWidget);
    expect(find.text('+2 条新回复'), findsOneWidget);
  });
  testWidgets(
    'node keeps rows after failure and retries the same page with deduplication',
    (tester) async {
      final api = _Pages()..fail = true;
      await render(
        tester,
        TopicStream(
          first: [_topic(1), _topic(2)],
          node: 'test',
          pagination: const V2Pagination(maximum: 2),
          refresh: () async {},
          storageKey: 'test',
        ),
        api,
      );
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(find.text('帖子1'), findsOneWidget);
      api.fail = false;
      await tester.tap(find.text('加载失败，点击重试'));
      await tester.pumpAndSettle();
      expect(api.requests, [2, 2]);
      expect(find.text('帖子2'), findsOneWidget);
      expect(find.text('帖子3'), findsOneWidget);
      expect(find.text('已到底'), findsOneWidget);
    },
  );
  testWidgets('全部 continues past a completely overlapping recent page', (
    tester,
  ) async {
    final api = _Pages();
    await render(
      tester,
      TopicStream(
        first: [_topic(1)],
        appendRecent: true,
        refresh: () async {},
        storageKey: 'test',
      ),
      api,
    );
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(api.requests, [1, 2]);
    expect(find.text('帖子1'), findsOneWidget);
    expect(find.text('帖子2'), findsOneWidget);
    expect(find.text('全站近期主题'), findsOneWidget);
  });
  testWidgets('restore custom layout, then change to a single node tab', (
    tester,
  ) async {
    const layout = FeedLayout([
      FeedSection('node:test', '节点测试'),
      FeedSection('all', '全部'),
    ], start: 'all');
    SharedPreferences.setMockInitialValues({
      FeedLayoutController.key: layout.encode(),
    });
    final c = ProviderContainer.test(
      overrides: [v2exApiProvider.overrideWithValue(_Pages())],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const Mv2App()),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('节点测试'), findsOneWidget);
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 1);
    final list = find.byKey(const PageStorageKey<String>('home-feed-all'));
    await tester.drag(list, const Offset(0, -450));
    await tester.pumpAndSettle();
    final scroll = tester.widget<ListView>(list).controller!;
    expect(scroll.offset, greaterThan(0));
    await tester.tap(find.text('全部'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    await c
        .read(feedLayoutProvider.notifier)
        .save(const FeedLayout([FeedSection('node:test', '节点测试')]));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('全部'), findsNothing);
    expect(find.text('帖子1'), findsOneWidget);
  });
}
