import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mv2/design_system/theme/mv2_theme.dart';
import 'package:mv2/features/nodes/application/nodes_providers.dart';
import 'package:mv2/features/feed/presentation/feed_layout_page.dart';
import 'package:mv2/features/nodes/presentation/nodes_page.dart';
import 'package:mv2/shared/models/models.dart';
import 'package:mv2/shared/models/node_visuals.dart';
import 'package:mv2/ui/components/node_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The 节点 tab must not build the whole ~1400-node directory: only the head of
/// the topic-count ranking is rendered, so pull-to-refresh cannot rebuild
/// thousands of cards and drop frames.
void main() {
  testWidgets(
    'node picker searches hidden names and distinguishes duplicates',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nodesProvider.overrideWith(
              (ref) async => [
                NodeVisuals.node(
                  key: 'programmer',
                  name: '程序员',
                  tags: const ['developer'],
                ),
                NodeVisuals.node(key: 'qna', name: '问与答'),
                NodeVisuals.node(key: 'one', name: '同名'),
                NodeVisuals.node(key: 'two', name: '同名'),
              ],
            ),
          ],
          child: MaterialApp(
            theme: Mv2ThemeData.light(),
            home: const FeedLayoutPage(),
          ),
        ),
      );
      await tester.tap(find.text('添加分类或节点'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('问与答'),
        ),
        findsOneWidget,
      );
      expect(find.text('qna'), findsNothing);
      expect(find.text('one'), findsOneWidget);
      expect(find.text('two'), findsOneWidget);
      for (final query in ['developer', 'Programmer']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump();
        expect(find.text('程序员'), findsOneWidget);
        expect(find.text('同名'), findsNothing);
        expect(find.textContaining('/go/'), findsNothing);
        expect(find.text('programmer'), findsNothing);
      }
    },
  );

  testWidgets('热门节点 caps the eager card list', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final container = ProviderContainer(
      overrides: [
        nodesProvider.overrideWith(
          (ref) async => <V2Node>[
            for (var i = 0; i < 40; i++)
              NodeVisuals.node(
                key: 'node$i',
                name: '节点 $i',
                topicCount: 1000 - i,
                tags: const ['developer'],
              ),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: Mv2ThemeData.light(),
          home: const NodesPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(NodeCard), findsNWidgets(NodesPage.hotNodeLimit));
    expect(find.text('developer'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
