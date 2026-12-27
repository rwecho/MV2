import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../ui/components/mv2_page_header.dart';

import '../../../core/data/v2ex_providers.dart';
import '../../../core/errors/failures.dart';
import '../../../core/errors/feedback_issue.dart';
import '../../../design_system/tokens/mv2_spacing.dart';
import '../../../shared/models/models.dart';
import '../../../shared/models/topic_detail.dart';
import '../../../ui/components/mv2_page_scaffold.dart';
import '../../../ui/components/mv2_refreshable.dart';
import '../../../ui/components/topic_item.dart';
import '../../blocked/application/blocked_content.dart';
import '../../blocked/application/blocked_users_controller.dart';
import '../../topic/application/open_topic.dart';

/// A node continues in the same node. Only 全部 continues into /recent.
/// Other categories explicitly offer the separate site-wide list.
class TopicStream extends ConsumerStatefulWidget {
  const TopicStream({
    super.key,
    required this.first,
    required this.refresh,
    required this.storageKey,
    this.controller,
    this.node,
    this.recent = false,
    this.appendRecent = false,
    this.pagination = const V2Pagination(),
    this.onBrowseRecent,
  });
  final List<V2Topic> first;
  final Future<void> Function() refresh;
  final String storageKey;
  final ScrollController? controller;
  final String? node;
  final bool recent;
  final bool appendRecent;
  final V2Pagination pagination;
  final VoidCallback? onBrowseRecent;
  @override
  ConsumerState<TopicStream> createState() => _TopicStreamState();
}

class _TopicStreamState extends ConsumerState<TopicStream>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _more = <V2Topic>[];
  late int _page;
  late bool _hasMore;
  int _generation = 0;
  bool _loading = false;
  bool _failed = false;
  void _reset() {
    _generation++;
    _more.clear();
    _page = widget.appendRecent ? 0 : widget.pagination.current;
    _hasMore = _page == 0 || widget.pagination.hasMore;
    _loading = _failed = false;
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(TopicStream old) {
    super.didUpdateWidget(old);
    if (old.first != widget.first || old.storageKey != widget.storageKey) {
      _reset();
    }
  }

  Future<void> _refresh() async {
    await widget.refresh();
    if (mounted) setState(_reset);
  }

  Future<void> _load() async {
    if (_loading || !_hasMore) return;
    final generation = _generation;
    final api = ref.read(v2exApiProvider);
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final ids = {
        for (final t in [...widget.first, ..._more]) t.id,
      };
      // The first recent pages can completely overlap /?tab=all. Bound
      // automatic catch-up, leaving an explicit button for heavily filtered lists.
      for (var attempt = 0; attempt < 3; attempt++) {
        final requested = _page + 1;
        final List<V2Topic> topics;
        final V2Pagination pagination;
        if (widget.recent || widget.appendRecent) {
          final page = await api.recent(requested);
          topics = page.topics;
          pagination = page.pagination;
        } else {
          final page = await api.nodePage(widget.node!, page: requested);
          topics = page.topics;
          pagination = page.pagination;
        }
        if (!mounted || generation != _generation) return;
        if (pagination.current != requested) throw const ParseFailure('分页未更新');
        final rows = BlockedContent.topics(
          ref.read(blockedUsersProvider),
          topics,
        ).where((t) => ids.add(t.id)).toList();
        _page = requested;
        _hasMore = pagination.hasMore;
        _more.addAll(rows);
        if (!_hasMore || rows.isNotEmpty) break;
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        FeedbackIssue.note(error);
        _failed = true;
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final count = widget.first.length + _more.length;
    return Mv2Refreshable(
      onRefresh: _refresh,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.depth == 0 &&
              n.metrics.axis == Axis.vertical &&
              (n.scrollDelta ?? 0) > 0 &&
              n.metrics.extentAfter < 420 &&
              !_failed &&
              !_loading &&
              _hasMore) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_failed) _load();
            });
          }
          return false;
        },
        child: ListView.separated(
          key: PageStorageKey(widget.storageKey),
          controller: widget.controller,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            Mv2Spacing.pageNarrow,
            0,
            Mv2Spacing.pageNarrow,
            Mv2PageScaffold.bottomContentInset(context),
          ),
          itemCount: count + 1,
          separatorBuilder: (_, _) => const SizedBox(height: Mv2Spacing.x3),
          itemBuilder: (context, i) {
            if (i == count) {
              if (_loading) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator.adaptive(),
                  ),
                );
              }
              if (_hasMore) {
                return TextButton(
                  onPressed: _load,
                  child: Text(_failed ? '加载失败，点击重试' : '加载更多'),
                );
              }
              if (widget.onBrowseRecent != null) {
                return TextButton(
                  onPressed: widget.onBrowseRecent,
                  child: const Text('浏览全站近期主题 →'),
                );
              }
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: Text('已到底')),
              );
            }
            final t = i < widget.first.length
                ? widget.first[i]
                : _more[i - widget.first.length];
            final row = TopicItem(
              topic: t,
              showNodeBadge: widget.node == null,
              onTap: () => openTopic(
                context,
                t.id,
                initialTitle: t.title,
                source: widget.node == null ? 'feed' : 'node',
              ),
            );
            if (widget.appendRecent && i == widget.first.length) {
              return Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('全站近期主题'),
                  ),
                  row,
                ],
              );
            }
            return row;
          },
        ),
      ),
    );
  }
}

final _recentProvider = FutureProvider.autoDispose((ref) async {
  final blocked = ref.watch(blockedUsersProvider);
  final page = await ref.watch(v2exApiProvider).recent(1);
  return (
    topics: BlockedContent.topics(blocked, page.topics),
    pagination: page.pagination,
  );
});

class RecentTopicsPage extends ConsumerWidget {
  const RecentTopicsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Mv2PageScaffold(
    header: Mv2SecondaryHeader(title: '全站近期主题', onBack: () => context.pop()),
    child: ref
        .watch(_recentProvider)
        .when(
          loading: () =>
              const Center(child: CircularProgressIndicator.adaptive()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(_recentProvider),
              child: const Text('重新加载'),
            ),
          ),
          data: (page) => TopicStream(
            first: page.topics,
            pagination: page.pagination,
            recent: true,
            storageKey: 'recent',
            refresh: () => ref.refresh(_recentProvider.future),
          ),
        ),
  );
}
