import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/failures.dart';
import '../../../design_system/effects/mv2_glass.dart';
import '../../../design_system/theme/mv2_theme.dart';
import '../../../design_system/tokens/mv2_radius.dart';
import '../../../design_system/tokens/mv2_spacing.dart';
import '../../../shared/models/models.dart';
import '../../blocked/application/blocked_content.dart';
import '../../blocked/application/blocked_users_controller.dart';
import '../../../ui/components/mv2_error_feedback.dart';
import '../../../ui/components/mv2_page_header.dart';
import '../../../ui/components/mv2_page_scaffold.dart';
import '../../../ui/components/mv2_refreshable.dart';
import '../../../ui/components/states/mv2_skeleton.dart';
import '../../../ui/components/states/mv2_state_view.dart';
import '../../../ui/primitives/mv2_avatar.dart';
import '../../topic/application/open_topic.dart';
import '../application/member_providers.dart';

/// Public member profile (`/member/{username}`).
///
/// The card reuses the identity language of `designs/07-profile-my.png`
/// (avatar + username + `V2EX #id`, then a stats strip). Unlike the signed-in
/// profile, the public page usually exposes no counters, so the strip is built
/// only from the counters that are non-null — it is hidden entirely rather than
/// claiming `0`.
class MemberPage extends ConsumerWidget {
  const MemberPage({super.key, required this.username});

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(memberProvider(username));
    ref.listen(
      memberProvider(username),
      (p, n) => mv2ToastLoadError(context, p, n),
    );

    return Mv2PageScaffold(
      header: Mv2SecondaryHeader(title: '用户主页', onBack: () => context.pop()),
      child: profile.when(
        skipLoadingOnReload: true,
        loading: () => const _MemberSkeleton(),
        // The API folds a 404 into `null`, but a direct [NotFoundFailure] can
        // still arrive from the transport — both mean "no such member".
        error: (error, _) => error is NotFoundFailure
            ? const _MemberNotFound()
            : Mv2StateView(
                kind: Mv2StateKind.error,
                actionLabel: '重试',
                onAction: () => ref.invalidate(memberProvider(username)),
              ),
        data: (data) => data == null
            ? const _MemberNotFound()
            : _MemberBody(
                key: ValueKey(username),
                profile: data,
                username: username,
              ),
      ),
    );
  }
}

/// Empty state for a missing/renamed member.
class _MemberNotFound extends StatelessWidget {
  const _MemberNotFound();

  @override
  Widget build(BuildContext context) {
    return const Mv2StateView(
      kind: Mv2StateKind.empty,
      title: '用户不存在',
      description: '该用户可能已注销，或用户名有误。',
    );
  }
}

class _MemberBody extends ConsumerWidget {
  const _MemberBody({super.key, required this.profile, required this.username});
  final V2Profile profile;
  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final blocked = ref
        .watch(blockedUsersProvider)
        .contains(profile.user.username);
    return DefaultTabController(
      length: 2,
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * .4,
              ),
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: _MemberHeaderCard(profile: profile),
              ),
            ),
            if (blocked)
              const Expanded(child: Center(child: Text('已屏蔽此用户')))
            else ...[
              TabBar(
                labelColor: colors.accent,
                unselectedLabelColor: colors.textSecondary,
                labelStyle: context.text.itemTitle,
                indicatorColor: colors.accent,
                dividerColor: colors.divider,
                tabs: const [
                  Tab(text: '主题'),
                  Tab(text: '回复'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final replies in [false, true])
                      _MemberActivity(username: username, replies: replies),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MemberActivity extends ConsumerStatefulWidget {
  const _MemberActivity({required this.username, required this.replies});
  final String username;
  final bool replies;

  @override
  ConsumerState<_MemberActivity> createState() => _MemberActivityState();
}

class _MemberActivityState extends ConsumerState<_MemberActivity>
    with AutomaticKeepAliveClientMixin {
  int _pages = 1;
  @override
  bool get wantKeepAlive => true;

  MemberActivityQuery _query(int page) =>
      (username: widget.username, replies: widget.replies, page: page);

  Future<void> _refresh() async {
    for (var page = 2; page <= _pages; page++) {
      ref.invalidate(memberActivityProvider(_query(page)));
    }
    setState(() => _pages = 1);
    await Future.wait<Object?>([
      ref.refresh(memberProvider(widget.username).future),
      ref.refresh(memberActivityProvider(_query(1)).future),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final blocked = ref.watch(blockedUsersProvider);
    final rows = <V2Topic>[];
    // Do not deduplicate replies by topic: one person can reply several
    // times to the same discussion. The link's fragment is the total reply
    // count on V2EX, not the floor of the member's own comment.
    final ids = <int>{};
    var current = 1;
    var result = ref.watch(memberActivityProvider(_query(current)));
    while (result.hasValue) {
      final page = result.requireValue;
      rows.addAll(
        BlockedContent.topics(
          blocked,
          page.topics,
        ).where((row) => widget.replies || ids.add(row.id)),
      );
      if (current == _pages ||
          !page.pagination.hasMore ||
          result.isLoading ||
          result.hasError) {
        break;
      }
      result = ref.watch(memberActivityProvider(_query(++current)));
    }
    final label = widget.replies ? '回复' : '主题';
    final colors = context.colors;
    Widget footer() {
      if (result.isLoading) return const CircularProgressIndicator.adaptive();
      final error = result.error;
      if (error is AuthFailure || error is NotFoundFailure) {
        return Text(
          '当前无法查看该用户的$label',
          style: context.text.bodySmall.copyWith(color: colors.textSecondary),
        );
      }
      if (result.hasError) {
        return TextButton(
          onPressed: () =>
              ref.invalidate(memberActivityProvider(_query(current))),
          child: const Text('加载失败，点击重试'),
        );
      }
      if (result.value?.pagination.hasMore == true) {
        return TextButton(
          onPressed: () => setState(() => _pages = current + 1),
          child: const Text('加载更多'),
        );
      }
      if (rows.isEmpty) {
        return Text(
          '暂无公开$label',
          style: context.text.bodySmall.copyWith(color: colors.textSecondary),
        );
      }
      return const SizedBox.shrink();
    }

    return Mv2Refreshable(
      onRefresh: _refresh,
      child: ListView.separated(
        key: PageStorageKey(_query(1)),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          Mv2PageScaffold.bottomContentInset(context),
        ),
        itemCount: rows.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == rows.length) {
            return Padding(
              padding: EdgeInsets.only(top: rows.isEmpty ? 52 : 4),
              child: Center(child: footer()),
            );
          }
          final row = rows[index];
          final excerpt = row.excerpt;
          return Mv2Surface(
            shadowed: false,
            borderRadius: Mv2Radius.allMd,
            padding: const EdgeInsets.all(16),
            onTap: () => openTopic(
              context,
              row.id,
              initialTitle: row.title,
              source: 'member',
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    if (row.node.key != 'unknown') row.node.name,
                    if (row.createdAtLabel.isNotEmpty) row.createdAtLabel,
                    if (!widget.replies) '${row.replyCount} 条回复',
                  ].join('  ·  '),
                  style: context.text.metadata.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 7),
                if (widget.replies) ...[
                  Text(
                    excerpt == null || excerpt.isEmpty ? '查看原回复' : excerpt,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.body.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '回复于「${row.title}」',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ] else
                  Text(
                    row.title,
                    style: context.text.itemTitle.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Identity card: avatar + username + member number + tagline, and the stat
/// strip when the page exposes counters.
class _MemberHeaderCard extends StatelessWidget {
  const _MemberHeaderCard({required this.profile});

  final V2Profile profile;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final user = profile.user;
    final tagline = user.tagline;
    final memberLabel = user.id == null ? 'V2EX' : 'V2EX #${user.id}';
    // `V2EX #1 · 加入于 2010-04-25` when the page exposes the join date.
    final subtitle = profile.joinedAtLabel == null
        ? memberLabel
        : '$memberLabel · 加入于 ${profile.joinedAtLabel}';

    // Only counters present on this page are shown; `null` is never rendered
    // as `0`.
    final stats = <(String, String)>[
      if (profile.topicCount != null) ('${profile.topicCount}', '主题'),
      if (profile.replyCount != null) ('${profile.replyCount}', '回复'),
      if (profile.favoriteCount != null) ('${profile.favoriteCount}', '收藏'),
    ];

    return Mv2Surface(
      shadowed: false,
      padding: const EdgeInsets.all(Mv2Spacing.x4),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Mv2Avatar(user: user, size: 56),
              const SizedBox(width: Mv2Spacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      user.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.itemTitle.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: context.text.metadata.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    if (tagline != null && tagline.isNotEmpty) ...<Widget>[
                      const SizedBox(height: Mv2Spacing.x1),
                      Text(
                        tagline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (stats.isNotEmpty) ...<Widget>[
            const SizedBox(height: Mv2Spacing.x4),
            Row(
              children: <Widget>[
                for (var i = 0; i < stats.length; i++) ...<Widget>[
                  if (i > 0)
                    Container(
                      width: 1,
                      height: Mv2Spacing.x8,
                      color: colors.divider,
                    ),
                  Expanded(
                    child: _StatTile(value: stats[i].$1, label: stats[i].$2),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One third of the profile statistics strip.
class _StatTile extends StatelessWidget {
  const _StatTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style: context.text.stat.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: Mv2Spacing.x1),
        Text(
          label,
          style: context.text.metadata.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

/// Profile-shaped skeleton shown while `/member/{username}` is in flight.
class _MemberSkeleton extends StatelessWidget {
  const _MemberSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        Mv2Spacing.pageNarrow,
        Mv2Spacing.x3,
        Mv2Spacing.pageNarrow,
        Mv2PageScaffold.bottomContentInset(context),
      ),
      children: const <Widget>[
        Mv2Surface(
          padding: EdgeInsets.all(Mv2Spacing.x4),
          child: Row(
            children: <Widget>[
              Mv2SkeletonBox(width: 56, height: 56, radius: Mv2Radius.pill),
              SizedBox(width: Mv2Spacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Mv2SkeletonBox(width: 120, height: 18),
                    SizedBox(height: Mv2Spacing.x2),
                    Mv2SkeletonBox(width: 72, height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: Mv2Spacing.x5),
        TopicItemSkeleton(),
        SizedBox(height: Mv2Spacing.x3),
        TopicItemSkeleton(),
      ],
    );
  }
}
