import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/app/app.dart';
import 'package:mv2/core/data/v2ex_providers.dart';
import 'package:mv2/features/feed/application/feed_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_container.dart';

void main() {
  testWidgets('add a node in Settings, make it the start page, then restart', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<ProviderContainer> boot() async {
      final c = ProviderContainer.test(
        overrides: [v2exApiProvider.overrideWithValue(fixtureApi())],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const Mv2App()),
      );
      await settle();
      return c;
    }

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await settle();
      await tester.tap(target);
      await settle();
    }

    final first = await boot();
    await tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('我的'),
      ),
    );
    await tap(find.byIcon(Icons.settings_outlined));
    await tap(find.text('首页分类'));
    await tap(find.byTooltip('隐藏').first);
    await tap(find.text('添加分类或节点'));
    await tester.enterText(find.byType(TextField), 'programmer');
    await settle();
    await tap(find.text('程序员'));
    await tap(find.text('上次浏览的分类').hitTestable());
    await tap(find.text('程序员').last);
    await tap(find.text('保存'));
    expect(first.read(feedLayoutProvider).start, 'node:programmer');
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();

    final second = await boot();
    final layout = second.read(feedLayoutProvider);
    expect(layout.sections.map((e) => e.id), isNot(contains('tech')));
    expect(layout.sections.last.id, 'node:programmer');
    expect(layout.start, 'node:programmer');
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      layout.sections.length - 1,
    );
  });
}
