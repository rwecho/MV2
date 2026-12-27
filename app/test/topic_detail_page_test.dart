import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/core/data/v2ex_api.dart';
import 'package:mv2/core/data/v2ex_providers.dart';
import 'package:mv2/design_system/theme/mv2_theme.dart';
import 'package:mv2/features/topic/application/topic_providers.dart';
import 'package:mv2/features/library/application/reading_progress.dart';
import 'package:mv2/features/topic/presentation/topic_detail_page.dart';
import 'package:mv2/shared/models/models.dart';
import 'package:mv2/shared/models/topic_detail.dart';
import 'package:mv2/shared/models/write_result.dart';
import 'package:mv2/ui/components/mv2_reply_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixture_api.dart';
import 'support/test_container.dart';

/// Records 感谢 calls so the reply like button can be observed.
class _RecordingThanksApi extends FixtureV2exApi {
  _RecordingThanksApi() : super(latency: Duration.zero);

  final List<String> thanked = <String>[];

  @override
  Future<V2WriteResult> thankReply(String replyId, String once) async {
    thanked.add(replyId);
    return const V2WriteResult(success: true);
  }
}

/// Reading the replies down should dock the topic title into the top bar and
/// slide the floating reply bar away; scrolling back restores both.
void main() {
  Future<void> revealFirst(WidgetTester tester, Finder matches) async {
    // Lazy rows may not exist yet, and the same author can have many replies.
    for (var i = 0; i < 30 && matches.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(matches, findsWidgets);
    await tester.ensureVisible(matches.first);
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Pumps the topic page and waits for the fixture to resolve.
  ///
  /// [signedIn] overrides the detail with a `once` token so write actions run
  /// (the bundled fixture is the anonymous page, which has none).
  Future<void> pumpTopic(
    WidgetTester tester, {
    V2exApi? api,
    bool signedIn = false,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final resolved = api ?? FixtureV2exApi(latency: Duration.zero);
    final container = ProviderContainer(
      overrides: [
        // Zero latency so pagination cannot leave a pending timer behind.
        v2exApiProvider.overrideWithValue(resolved),
        if (signedIn)
          topicDetailProvider.overrideWith(
            (ref, args) async =>
                (await resolved.topicDetail(args.topicId))
                    .copyWith(once: 'token'),
          ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: const TopicDetailPage(topicId: 1),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Scrolls the article until the 分享 action is on screen, then taps it.
  Future<void> tapShare(WidgetTester tester) async {
    final share = find.text('分享');
    await tester.scrollUntilVisible(
      share,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(share);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets(
    'reading retains the topic context and hides only the reply composer',
    (tester) async {
      // Short but wide viewport: scrollable without squeezing `_AuthorRow`.
      tester.view.physicalSize = const Size(600, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final container = ProviderContainer(
        overrides: [v2exApiProvider.overrideWithValue(fixtureApi())],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: Mv2ThemeData.light(),
            home: const TopicDetailPage(topicId: 1),
          ),
        ),
      );
      await tester.pump();
      // Fixture latency + skeleton.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      final title = container
          .read(topicDetailProvider(const TopicDetailArgs(1)))
          .value!
          .topic
          .title;

      // The compact toolbar retains context after the article title leaves.
      // Only the reply composer retreats while reading.
      expect(find.text(title), findsWidgets);
      expect(
        tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
        Offset.zero,
      );

      await tester.drag(find.byType(ListView), const Offset(0, -240));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
        isNot(Offset.zero),
      );
      expect(
        tester
            .widget<AdaptiveScaffold>(find.byType(AdaptiveScaffold))
            .appBarHidden,
        isFalse,
      );

      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
        Offset.zero,
      );
      expect(
        tester
            .widget<AdaptiveScaffold>(find.byType(AdaptiveScaffold))
            .appBarHidden,
        isFalse,
      );
    },
  );

  testWidgets('phone title uses the space between back and topic actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final container = ProviderContainer(
      overrides: [v2exApiProvider.overrideWithValue(fixtureApi())],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          onGenerateRoute: (_) =>
              MaterialPageRoute<void>(builder: (_) => const Scaffold()),
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(builder: (_) => const Scaffold()),
            MaterialPageRoute<void>(
              builder: (_) => const TopicDetailPage(topicId: 1),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));
    final title = container
        .read(topicDetailProvider(const TopicDetailArgs(1)))
        .value!
        .topic
        .title;
    final toolbarTitle = find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );
    expect(toolbarTitle, findsOneWidget);
    expect(tester.getSize(toolbarTitle).width, greaterThan(140));
    final bar = tester
        .widget<AdaptiveScaffold>(find.byType(AdaptiveScaffold))
        .appBar!;
    expect(bar.actions!.single.effectiveLabel, '更多');
    bar.actions!.single.onPressed();
    await tester.pumpAndSettle();
    expect(find.text('更多操作'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.textContaining('收藏'),
      ),
      findsOneWidget,
    );
    Navigator.pop(tester.element(find.byType(BottomSheet)));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.arrow_back_ios_new_rounded),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('split pane retains its own title after scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final container = ProviderContainer(
      overrides: [v2exApiProvider.overrideWithValue(fixtureApi())],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: const TopicDetailPage(topicId: 1, inPane: true),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    final header = find.byKey(const ValueKey('topic-pane-title'));
    final top = tester.getTopLeft(header);
    final bar = tester
        .widget<AdaptiveScaffold>(find.byType(AdaptiveScaffold))
        .appBar!;
    expect(bar.titleWidget, isNull);
    expect(bar.title, isNull);
    expect(bar.actions, isNotEmpty);
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(header), top);
    expect(
      find.descendant(of: header, matching: find.byType(Text)),
      findsWidgets,
    );
    expect(
      tester
          .widget<AdaptiveScaffold>(find.byType(AdaptiveScaffold))
          .appBarHidden,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('long-pressing a reply opens 回复 / 复制 / 举报', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final container = ProviderContainer(
      overrides: [v2exApiProvider.overrideWithValue(fixtureApi())],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: const TopicDetailPage(topicId: 1),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // Bring the first reply into view (the article precedes it).
    final authors = find.text('@sentinelK');
    await revealFirst(tester, authors);
    await tester.pump();

    await tester.longPress(authors.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('回复'), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('举报'), findsOneWidget);
  });

  group('分享', () {
    const channel = MethodChannel('dev.fluttercommunity.plus/share');

    /// 分享入口现在先弹「分享主题」面板；这里滚到分享按钮、点开面板。
    Future<void> openShareSheet(WidgetTester tester) async {
      await tapShare(tester);
      expect(find.text('生成分享图'), findsOneWidget);
    }

    testWidgets('分享链接走系统分享面板', (tester) async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            return 'success';
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await pumpTopic(tester);
      await openShareSheet(tester);
      await tester.tap(find.text('分享链接'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(calls, hasLength(1));
      expect(calls.single.method, 'share');
      expect(
        calls.single.arguments['text'],
        contains('https://www.v2ex.com/t/1'),
      );
    });

    testWidgets('分享面板挂载长图与复制入口', (tester) async {
      await pumpTopic(tester);
      await openShareSheet(tester);

      expect(find.text('生成分享图'), findsOneWidget);
      expect(find.text('分享链接'), findsOneWidget);
      expect(find.text('复制链接'), findsOneWidget);
    });

    testWidgets('复制链接写入剪贴板', (tester) async {
      final clipboard = <String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            if (call.method == 'Clipboard.setData') {
              clipboard.add(call.arguments['text'] as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await pumpTopic(tester);
      await openShareSheet(tester);
      await tester.tap(find.text('复制链接'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(clipboard, contains('https://www.v2ex.com/t/1'));
      expect(find.text('链接已复制'), findsOneWidget);
    });

    testWidgets('a failing share channel falls back to the clipboard', (
      tester,
    ) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            throw PlatformException(code: 'error', message: 'unavailable');
          });
      // The clipboard fallback writes through the platform channel.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            SystemChannels.platform,
            (MethodCall call) async => null,
          );
      addTearDown(() {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await pumpTopic(tester);
      await openShareSheet(tester);
      await tester.tap(find.text('分享链接'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('无法打开分享面板，链接已复制到剪贴板'), findsOneWidget);
    });
  });

  group('回复排序', () {
    testWidgets('回复区的排序 chip 打开面板，选热度写入全局排序', (tester) async {
      await pumpTopic(tester);

      // Header chip shows the current sort (默认 时间).
      await tester.scrollUntilVisible(
        find.text('时间'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('时间'));
      await tester.pumpAndSettle();

      expect(find.text('回复排序'), findsOneWidget);
      await tester.tap(find.text('热度'));
      await tester.pumpAndSettle();

      // The chip now reads 热度 — the global setting changed and the
      // reply section rebuilt under it.
      expect(find.text('热度'), findsOneWidget);
      expect(find.text('时间'), findsNothing);
    });
  });

  testWidgets('the reply row offers 感谢 / 引用 but no like', (tester) async {
    final api = _RecordingThanksApi();
    await pumpTopic(tester, api: api, signedIn: true);

    // Scroll the first reply into view.
    final author = find.text('@sentinelK');
    await revealFirst(tester, author);
    await tester.pump();

    // V2EX has no reply like, so the dead 👍 was removed.
    expect(find.byIcon(Icons.thumb_up_outlined), findsNothing);
    expect(find.byIcon(Icons.thumb_up_rounded), findsNothing);
    expect(find.text('感谢'), findsWidgets);
    // The ❤️ count is V2EX's 感谢数 and now rides next to the reply header.
    final firstHeader = find.byWidgetPredicate(
      (widget) => widget is Mv2ReplyHeader && widget.reply.floor == 1,
    );
    expect(firstHeader, findsOneWidget);
    expect(
      find.descendant(of: firstHeader, matching: find.text('8')),
      findsOneWidget,
    );
    expect(api.thanked, isEmpty);
  });

  testWidgets('renders answers as nested 楼中楼 rows', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final base = await FixtureV2exApi(latency: Duration.zero).topicDetail(1);
    final detail = base.copyWith(
      pagination: const V2Pagination(current: 1, maximum: 1),
      replies: <V2Reply>[
        V2Reply(
          id: 'r_1',
          floor: 1,
          author: V2User(username: 'alice'),
          content: '第一楼',
          contentHtml: '<p>第一楼</p>',
          createdAtLabel: '1 小时前',
        ),
        V2Reply(
          id: 'r_2',
          floor: 2,
          author: V2User(username: 'bob'),
          content: '第二楼',
          contentHtml: '<p>第二楼</p>',
          createdAtLabel: '1 小时前',
        ),
        V2Reply(
          id: 'r_3',
          floor: 3,
          author: V2User(username: 'carol'),
          content: '@alice 回复第一楼',
          contentHtml: '@<a href="/member/alice">alice</a> 回复第一楼',
          createdAtLabel: '1 小时前',
          mentions: const <String>['alice'],
        ),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        v2exApiProvider.overrideWithValue(
          FixtureV2exApi(latency: Duration.zero),
        ),
        topicDetailProvider.overrideWith((ref, args) async => detail),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: const TopicDetailPage(topicId: 1),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    await revealFirst(tester, find.text('@alice'));

    Finder header(int floor) => find.byWidgetPredicate(
      (widget) => widget is Mv2ReplyHeader && widget.reply.floor == floor,
    );

    // The reply to floor 1 is drawn between floors 1 and 2, and is indented
    // relative to its parent.
    expect(find.text('@carol'), findsOneWidget);
    expect(
      tester.getTopLeft(header(3)).dy,
      lessThan(tester.getTopLeft(header(2)).dy),
    );
    expect(
      tester.getTopLeft(header(3)).dx,
      greaterThan(tester.getTopLeft(header(1)).dx),
    );
  });

  testWidgets('tapping a #N reference jumps to that reply', (tester) async {
    tester.view.physicalSize = const Size(600, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final base = await FixtureV2exApi(latency: Duration.zero).topicDetail(1);
    // The last floor references floor 1 with the V2EX `@<a>user</a> #N` form.
    // Pinned to one page so scrolling never appends the fixture replies.
    final detail = base.copyWith(
      pagination: const V2Pagination(current: 1, maximum: 1),
      replies: <V2Reply>[
        for (var floor = 1; floor <= 30; floor++)
          V2Reply(
            id: 'r_$floor',
            floor: floor,
            author: V2User(username: floor == 1 ? 'sentinelK' : 'member$floor'),
            content: '第 $floor 楼的内容',
            contentHtml: floor == 30
                ? '@<a href="/member/sentinelK">sentinelK</a> #1 引用一下'
                : '<p>第 $floor 楼的内容</p>',
            createdAtLabel: '1 小时前',
          ),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        v2exApiProvider.overrideWithValue(
          FixtureV2exApi(latency: Duration.zero),
        ),
        topicDetailProvider.overrideWith((ref, args) async => detail),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: const TopicDetailPage(topicId: 1),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final chip = find.text('#1');
    await tester.scrollUntilVisible(
      chip,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();

    final controller = tester
        .widget<ListView>(find.byType(ListView).first)
        .controller!;
    final before = controller.offset;
    expect(before, greaterThan(0));
    expect(find.text('@sentinelK'), findsNothing);

    await tester.tap(chip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // Scrolled back up to floor 1, which is now on screen.
    expect(controller.offset, lessThan(before));
    expect(find.text('@sentinelK'), findsOneWidget);
  });

  testWidgets('initialFloor opens the topic at that reply', (tester) async {
    tester.view.physicalSize = const Size(600, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final base = await FixtureV2exApi(latency: Duration.zero).topicDetail(1);
    final detail = base.copyWith(
      pagination: const V2Pagination(current: 1, maximum: 1),
      replies: <V2Reply>[
        for (var floor = 1; floor <= 30; floor++)
          V2Reply(
            id: 'r_$floor',
            floor: floor,
            author: V2User(username: 'member$floor'),
            content: '第 $floor 楼的内容',
            contentHtml: '<p>第 $floor 楼的内容</p>',
            createdAtLabel: '1 小时前',
          ),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        v2exApiProvider.overrideWithValue(
          FixtureV2exApi(latency: Duration.zero),
        ),
        topicDetailProvider.overrideWith((ref, args) async => detail),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          // `/topic/1?floor=30` from a `#reply30` link.
          home: const TopicDetailPage(topicId: 1, initialFloor: 30),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    final controller = tester
        .widget<ListView>(find.byType(ListView).first)
        .controller!;
    expect(controller.offset, greaterThan(0));
    expect(find.text('@member30'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(container.read(readingProgressProvider)[1]?.floor, 30);
    await tester.drag(find.byType(ListView).first, const Offset(0, 520));
    await tester.pumpAndSettle();
    expect(
      container.read(readingProgressProvider)[1]?.floor,
      inInclusiveRange(1, 29),
    );
  });

  group('mv2ReplyFloorPrefill', () {
    test('always seeds the @user #floor reference', () {
      // The mention is what fires V2EX's notification, so every reply opened
      // from a comment carries it — not just the ambiguous-author case.
      expect(mv2ReplyFloorPrefill(author: 'alice', floor: 1), '@alice #1 ');
      expect(mv2ReplyFloorPrefill(author: 'bob', floor: 33), '@bob #33 ');
    });

    test('anonymous replies seed the bare floor marker', () {
      expect(mv2ReplyFloorPrefill(author: '匿名', floor: 3), '#3 ');
      expect(mv2ReplyFloorPrefill(author: '', floor: 3), '#3 ');
    });
  });

  group('mv2ResolveMentionTarget', () {
    V2Reply reply(int floor, String author) => V2Reply(
      floor: floor,
      author: V2User(username: author),
      content: '内容',
      createdAtLabel: '1 小时前',
    );

    test('picks the nearest earlier reply by that member', () {
      final replies = <V2Reply>[
        reply(1, 'alice'),
        reply(2, 'bob'),
        reply(3, 'alice'),
        reply(4, 'carol'),
        reply(5, 'alice'),
      ];
      // From floor 6, alice's latest earlier reply is floor 5.
      expect(
        mv2ResolveMentionTarget(
          sourceFloor: 6,
          username: 'alice',
          replies: replies,
        )?.floor,
        5,
      );
      // From floor 3, only floors < 3 count → floor 1.
      expect(
        mv2ResolveMentionTarget(
          sourceFloor: 3,
          username: 'alice',
          replies: replies,
        )?.floor,
        1,
      );
      // A member who never replied earlier has no target.
      expect(
        mv2ResolveMentionTarget(
          sourceFloor: 6,
          username: 'dave',
          replies: replies,
        ),
        isNull,
      );
      // Self/forward references are not targets.
      expect(
        mv2ResolveMentionTarget(
          sourceFloor: 1,
          username: 'alice',
          replies: replies,
        ),
        isNull,
      );
    });

    test('prefers the explicit #floor over recency', () {
      final replies = <V2Reply>[
        reply(1, 'alice'),
        reply(2, 'alice'),
        reply(3, 'bob'),
      ];
      expect(
        mv2ResolveMentionTarget(
          sourceFloor: 4,
          username: 'alice',
          mentionedFloor: 1,
          replies: replies,
        )?.floor,
        1,
      );
      // A stale floor the mentioned member does not own is ignored.
      expect(
        mv2ResolveMentionTarget(
          sourceFloor: 4,
          username: 'alice',
          mentionedFloor: 3,
          replies: replies,
        )?.floor,
        2,
      );
    });
  });
}
