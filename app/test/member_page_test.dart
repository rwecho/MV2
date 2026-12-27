import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mv2/core/errors/failures.dart';
import 'package:mv2/design_system/theme/mv2_theme.dart';
import 'package:mv2/features/member/application/member_providers.dart';
import 'package:mv2/features/member/presentation/member_page.dart';
import 'package:mv2/features/my/data/my_api.dart';
import 'package:mv2/shared/models/models.dart';
import 'package:mv2/shared/models/topic_detail.dart';
import 'package:mv2/ui/components/topic_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = V2Profile(
  user: V2User(username: 'demo', id: 12),
  topicCount: null,
  replyCount: null,
  favoriteCount: null,
);

V2Topic _row(int id, {String? reply}) => V2Topic(
  id: id,
  title: '主题 $id',
  author: _profile.user,
  createdAtLabel: '',
  node: const V2Node(icon: Icons.tag, key: 'dev', name: '开发'),
  excerpt: reply,
  replyCount: 4,
);

Future<void> _open(
  WidgetTester tester,
  MyTopicPage Function(MemberActivityQuery) load,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(375, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(body: TopicItem(topic: _row(9))),
      ),
      GoRoute(
        path: '/member/:username',
        builder: (_, state) =>
            MemberPage(username: state.pathParameters['username']!),
      ),
      GoRoute(
        path: '/topic/:id',
        builder: (_, state) => Scaffold(body: Text('原帖 ${state.uri}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        memberProvider('demo').overrideWith((ref) async => _profile),
        memberActivityProvider.overrideWith((ref, query) async => load(query)),
      ],
      child: MaterialApp.router(
        theme: Mv2ThemeData.light(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('demo'));
  await tester.pumpAndSettle();
  expect(find.text('用户主页'), findsOneWidget);
}

void main() {
  testWidgets(
    'tapping username opens public activity, keeping repeated replies and selected tab',
    (tester) async {
      await _open(
        tester,
        (q) => MyTopicPage(
          topics: q.replies
              ? [_row(3, reply: '先说一句'), _row(3, reply: '再补充一句')]
              : [_row(q.page)],
          pagination: V2Pagination(current: q.page, maximum: q.replies ? 1 : 2),
        ),
      );
      expect(find.text('主题 1'), findsOneWidget);
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(find.text('主题 2'), findsOneWidget);
      await tester.tap(find.text('回复'));
      await tester.pumpAndSettle();
      expect(find.text('先说一句'), findsOneWidget);
      await tester.tap(find.text('再补充一句'));
      await tester.pumpAndSettle();
      expect(find.text('原帖 /topic/3'), findsOneWidget);
      GoRouter.of(tester.element(find.text('原帖 /topic/3'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('再补充一句'), findsOneWidget);
      await tester.tap(find.text('主题'));
      await tester.pumpAndSettle();
      expect(find.text('主题 2'), findsOneWidget);
    },
  );
  testWidgets(
    'empty, failed and restricted activity remain distinct and retryable',
    (tester) async {
      var retry = false;
      await _open(tester, (q) {
        if (q.replies) throw const AuthFailure();
        if (!retry) throw const ParseFailure('changed');
        return MyTopicPage.empty;
      });
      retry = true;
      await tester.tap(find.text('加载失败，点击重试'));
      await tester.pumpAndSettle();
      expect(find.text('暂无公开主题'), findsOneWidget);
      await tester.tap(find.text('回复'));
      await tester.pumpAndSettle();
      expect(find.text('当前无法查看该用户的回复'), findsOneWidget);
      expect(find.text('暂无公开回复'), findsNothing);
    },
  );
}
