import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/app/app.dart';
import 'package:mv2/design_system/theme/mv2_theme.dart';
import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';

void main() {
  /// The bar is `adaptive_platform_ui`'s: on the test host (not iOS) it draws
  /// a Material NavigationBar from the same destinations.
  Finder tab(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  testWidgets('boots into the feed branch with the adaptive tab bar', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: Mv2App()));
    await tester.pump();
    // Let the fixture FutureProviders (250ms) fire so no timer outlives the
    // widget tree.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // The shell publishes one, and the page inside it another.
    expect(find.byType(AdaptiveScaffold), findsWidgets);
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in <String>['首页', '节点', '发布', '通知', '我的']) {
      expect(tab(label), findsOneWidget);
    }

    // Feed header: the title is published to the fixed toolbar (the
    // subtitle was dropped).
    expect(find.text('MV2'), findsWidgets);
  });

  testWidgets('tapping the 节点 destination switches branches', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: Mv2App()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(tab('节点'));
    // Feed/nodes providers resolve after an artificial 250ms delay and the
    // list renders shaking skeletons, so pump in steps instead of settling.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('热门节点'), findsOneWidget);
    expect(find.text('发现感兴趣的内容社区'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('profile, privacy and about keep one destination per setting', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: Mv2App()));
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await settle();
    await tester.tap(tab('我的'));
    await settle();
    expect(find.text('浏览历史'), findsOneWidget);
    expect(find.text('关于 MV2'), findsNothing);
    expect(find.text('阅读设置'), findsNothing);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle();
    for (final item in ['隐私政策', '数据删除', '屏蔽用户', '帮助与反馈', '关于 MV2']) {
      expect(find.text(item), findsOneWidget);
    }
    expect(find.text('GitHub'), findsNothing);
    expect(find.text('当前版本'), findsNothing);
    await tester.ensureVisible(find.text('关于 MV2'));
    await settle();
    await tester.tap(find.text('关于 MV2'));
    await settle();
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('数据来源 / 版本'), findsNothing);
    expect(find.text('本版更新'), findsOneWidget);
    expect(find.text('赞助 MV2 或恢复购买'), findsOneWidget);
  });

  testWidgets('light theme exposes the MV2 tokens', (tester) async {
    late Mv2Theme tokens;
    await tester.pumpWidget(
      MaterialApp(
        theme: Mv2ThemeData.light(),
        home: Builder(
          builder: (context) {
            tokens = context.mv2;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(tokens.colors.background, const Color(0xFFF7F8FA));
    expect(tokens.colors.accent, const Color(0xFF2563EB));
    expect(tokens.isDark, isFalse);
    expect(tokens.typography.scale, 1);
  });
}
