import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../ui/components/mv2_error_feedback.dart';
import '../../../ui/components/mv2_page_header.dart';
import '../../../ui/components/mv2_page_scaffold.dart';
import '../../../ui/components/mv2_refreshable.dart';
import '../../../ui/components/states/mv2_skeleton.dart';
import '../../../ui/components/states/mv2_state_view.dart';
import '../../feed/presentation/topic_stream.dart';
import '../application/nodes_providers.dart';

/// Topic stream for a single node (`/go/{node}`).
///
/// A secondary list page: back affordance + node title, then the same
/// [TopicItem] metrics as the home feed.
class NodeTopicPage extends ConsumerWidget {
  const NodeTopicPage({super.key, required this.nodeName, this.displayName});

  /// Node slug from the route (`/node/:key`).
  final String nodeName;

  /// Human-readable node title (`程序员`); falls back to the slug.
  final String? displayName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Mv2PageScaffold(
      header: Mv2SecondaryHeader(
        title: displayName ?? nodeName,
        onBack: () => context.pop(),
      ),
      child: NodeStream(nodeName: nodeName),
    );
  }
}

class NodeStream extends ConsumerWidget {
  const NodeStream({super.key, required this.nodeName, this.controller});
  final String nodeName;
  final ScrollController? controller;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = NodePageArgs(nodeName);
    final page = ref.watch(nodePageProvider(args));
    final bottomInset = Mv2PageScaffold.bottomContentInset(context);
    Future<void> refresh() => ref.refresh(nodePageProvider(args).future);
    ref.listen(
      nodePageProvider(args),
      (p, n) => mv2ToastLoadError(context, p, n),
    );

    return page.when(
      skipLoadingOnReload: true,
      loading: () => Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: const TopicListSkeleton(),
      ),
      error: (_, _) => Mv2RefreshableFill(
        onRefresh: refresh,
        child: Mv2StateView(
          kind: Mv2StateKind.error,
          actionLabel: '重试',
          onAction: () => ref.invalidate(nodePageProvider(args)),
        ),
      ),
      data: (data) {
        if (data.topics.isEmpty && !data.pagination.hasMore) {
          return Mv2RefreshableFill(
            onRefresh: refresh,
            child: const Mv2StateView(kind: Mv2StateKind.empty),
          );
        }
        return TopicStream(
          first: data.topics,
          pagination: data.pagination,
          node: nodeName,
          controller: controller,
          storageKey: 'node-$nodeName',
          refresh: refresh,
        );
      },
    );
  }
}
