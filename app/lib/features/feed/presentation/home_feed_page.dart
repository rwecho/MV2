import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';

import '../../../ui/components/adaptive/mv2_adaptive_destinations.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../ui/utils/mv2_breakpoints.dart';
import '../../../core/data/home_tab.dart';
import '../../../core/telemetry/mv2_analytics.dart';
import '../../../design_system/theme/mv2_theme.dart';
import '../../../design_system/tokens/mv2_motion.dart';
import '../../../design_system/tokens/mv2_spacing.dart';
import '../../../ui/components/mv2_error_feedback.dart';
import '../../../ui/components/mv2_page_scaffold.dart';
import '../../../ui/components/mv2_refreshable.dart';
import '../../../ui/components/mv2_scroll_collapse.dart';
import '../../../ui/components/mv2_tab_strip.dart';
import '../../../ui/components/states/mv2_skeleton.dart';
import '../../../ui/components/states/mv2_state_view.dart';
import '../application/feed_layout.dart';
import 'topic_stream.dart';
import '../../../ui/components/xna_item.dart';
import '../../auth/presentation/mv2_account_avatar.dart';
import '../../shell/application/shell_chrome.dart';
import '../../nodes/presentation/node_topic_page.dart';
import '../application/feed_providers.dart';

/// Home feed page.
///
/// The top row mirrors V2EX's own `#Tabs` (`技术 … VXNA`) instead of the four
/// ad-hoc segments from `designs/01-home-feed.png`; see
/// `docs/11-design-implementation-notes.md` (D14). The body is a horizontal
/// [PageView], so swiping the content moves between tabs and stays in sync with
/// the strip (both directions). The floating tab bar is drawn by `AppShell`, so
/// no `currentTab` is passed to [Mv2PageScaffold].
class HomeFeedPage extends ConsumerStatefulWidget {
  const HomeFeedPage({super.key});

  @override
  ConsumerState<HomeFeedPage> createState() => _HomeFeedPageState();
}

class _HomeFeedPageState extends ConsumerState<HomeFeedPage> {
  late final PageController _pageController;
  final _scroll = <String, ScrollController>{};
  ScrollController _controller(String id) =>
      _scroll.putIfAbsent(id, ScrollController.new);
  late int _index;
  DateTime? _lastTap;
  bool _syncing = false;
  int _initial(FeedLayout layout) {
    final id =
        layout.start ??
        ref.read(feedLayoutProvider.notifier).last ??
        ref.read(homeTabProvider).name;
    return layout.sections
        .indexWhere((s) => s.id == id)
        .clamp(0, layout.sections.length - 1);
  }

  void _sync(FeedLayout layout) {
    _syncing = true;
    _index = _initial(layout);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pageController.hasClients) _pageController.jumpToPage(_index);
      _syncing = false;
    });
  }

  void _select(int index) {
    final section = ref.read(feedLayoutProvider).sections[index];
    setState(() => _index = index);
    ref.read(feedLayoutProvider.notifier).remember(section.id);
    if (section.tab != null) {
      ref.read(homeTabProvider.notifier).select(section.tab!);
    }
  }

  /// True while a tap-driven page animation is running, so the provider
  /// listener does not fight the explicit `animateToPage`.
  bool _animatingFromTap = false;

  /// Hide the toolbar while reading; category tabs stay visible.
  bool _barCollapsed = false;
  final Mv2ScrollCollapseController _collapseController =
      Mv2ScrollCollapseController(maxNotificationDepth: 1);

  @override
  void initState() {
    super.initState();
    _index = _initial(ref.read(feedLayoutProvider));
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    for (final c in _scroll.values) {
      c.dispose();
    }
    _pageController.dispose();
    super.dispose();
  }

  /// Reading down hides the big header (and the shell's bottom bar); scrolling
  /// back brings them in again. Horizontal PageView scrolls are ignored by
  /// [Mv2ScrollCollapseController].
  bool _onScrollNotification(ScrollNotification notification) {
    final collapsed = _collapseController.handle(
      notification,
      isCollapsed: _barCollapsed,
    );
    if (collapsed != null && collapsed != _barCollapsed) {
      setState(() => _barCollapsed = collapsed);
      ref.read(shellBarCollapsedProvider.notifier).set(collapsed);
    }
    return false;
  }

  void _onTabSelected(int index) {
    final now = DateTime.now();
    if (index == _index) {
      if (_lastTap != null &&
          now.difference(_lastTap!) < const Duration(milliseconds: 350)) {
        final controller = _controller(
          ref.read(feedLayoutProvider).sections[index].id,
        );
        if (controller.hasClients) {
          controller.animateTo(
            0,
            duration: Mv2Motion.tab,
            curve: Mv2Motion.standard,
          );
        }
        _lastTap = null;
      } else {
        _lastTap = now;
      }
      return;
    }
    _lastTap = null;
    _animatingFromTap = true;
    _select(index);
    _pageController
        .animateToPage(
          index,
          duration: Mv2Motion.tab,
          curve: Mv2Motion.standard,
        )
        .whenComplete(() => _animatingFromTap = false);
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(feedLayoutProvider);
    final twoPane = mv2IsTwoPane(context);
    ref.listen(feedLayoutProvider, (_, next) => _sync(next));
    ref.listen<HomeTab>(homeTabProvider, (_, next) {
      if (ref.read(feedLayoutProvider.notifier).last == null) {
        setState(() => _sync(ref.read(feedLayoutProvider)));
      }
    });

    // The hosted iOS toolbar overlays the body; Android reserves its animated
    // app-bar height itself. Once hidden, only the status-bar safe area remains.
    final topInset = twoPane
        ? MediaQuery.paddingOf(context).top
        : _barCollapsed
        ? (PlatformInfo.isAndroid ? 0.0 : MediaQuery.paddingOf(context).top)
        : mv2ChromeTopInset(context);

    return AdaptiveScaffold(
      resizeToAvoidBottomInset: false,
      appBarHidden: _barCollapsed,
      appBar: AdaptiveAppBar(
        // The complete toolbar is hidden while reading, including its actions.
        titleWidget: twoPane
            ? null
            : AnimatedSize(
                duration: Mv2Motion.tab,
                curve: Mv2Motion.standard,
                alignment: Alignment.bottomLeft,
                child: AnimatedDefaultTextStyle(
                  key: const ValueKey<String>('mv2-feed-bar-title'),
                  duration: Mv2Motion.tab,
                  curve: Mv2Motion.standard,
                  style:
                      (_barCollapsed
                              ? context.text.itemTitle
                              : context.text.sectionTitle)
                          .copyWith(color: context.colors.textPrimary),
                  child: const Text('MV2'),
                ),
              ),
        actions: <AdaptiveAppBarAction>[
          AdaptiveAppBarAction(
            iosSymbol: 'magnifyingglass',
            icon: Icons.search_rounded,
            iconWidget: const Icon(Icons.search_rounded),
            label: '搜索',
            onPressed: () => context.push('/feed/search'),
          ),
          AdaptiveAppBarAction(
            iconWidget: const Mv2AccountAvatar(),
            label: '账号',
            onPressed: () {},
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          // The fixed toolbar draws over the page; the pinned tab strip sits
          // below it instead of underneath.
          AnimatedContainer(
            duration: Mv2Motion.tab,
            curve: Mv2Motion.standard,
            height: topInset,
            width: double.infinity,
          ),
          if (twoPane)
            SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Mv2Spacing.pageNarrow,
                  ),
                  child: Text(
                    'MV2',
                    style: context.text.itemTitle.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          Mv2TabStrip(
            labels: <String>[
              for (final section in layout.sections) section.label,
            ],
            selectedIndex: _index,
            onChanged: _onTabSelected,
          ),
          const SizedBox(height: Mv2Spacing.x3),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: PageView.builder(
                controller: _pageController,
                itemCount: layout.sections.length,
                onPageChanged: (index) {
                  if (!_syncing && !_animatingFromTap && index != _index) {
                    _select(index);
                  }
                },
                itemBuilder: (context, index) {
                  final section = layout.sections[index];
                  final controller = _controller(section.id);
                  final tab = section.tab;
                  return KeyedSubtree(
                    key: ValueKey(section.id),
                    child: tab == null
                        ? NodeStream(
                            nodeName: section.node,
                            controller: controller,
                          )
                        : tab.isAggregator
                        ? _XnaFeedBody(controller)
                        : _TopicFeedBody(tab: tab, controller: controller),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Topic-list tab (`/?tab={slug}`).
class _TopicFeedBody extends ConsumerWidget {
  const _TopicFeedBody({required this.tab, required this.controller});
  final ScrollController controller;

  final HomeTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> refresh() {
      // Mv2Refreshable 仅手势下拉触发,无需再区分触发方式。
      Mv2Analytics.logFeedRefresh(tab: tab.slug);
      return ref.read(feedProvider(tab).notifier).refresh();
    }

    ref.listen(feedProvider(tab), (p, n) => mv2ToastLoadError(context, p, n));

    return ref
        .watch(feedProvider(tab))
        .when(
          skipLoadingOnReload: true,
          data: (topics) {
            if (topics.isEmpty) {
              return Mv2RefreshableFill(
                onRefresh: refresh,
                child: const Mv2StateView(kind: Mv2StateKind.empty),
              );
            }
            return TopicStream(
              first: topics,
              controller: controller,
              storageKey: 'home-feed-${tab.name}',
              refresh: refresh,
              appendRecent: tab == HomeTab.all,
              onBrowseRecent: tab == HomeTab.all
                  ? null
                  : () => context.push('/recent'),
            );
          },
          loading: () => Padding(
            padding: EdgeInsets.only(
              bottom: Mv2PageScaffold.bottomContentInset(context),
            ),
            child: const TopicListSkeleton(),
          ),
          error: (_, _) => Mv2RefreshableFill(
            onRefresh: refresh,
            child: Mv2StateView(
              kind: Mv2StateKind.error,
              actionLabel: '重试',
              onAction: () => ref.invalidate(feedProvider(tab)),
            ),
          ),
        );
  }
}

/// The VXNA aggregator tab (`/xna`): external articles, not on-site topics.
class _XnaFeedBody extends ConsumerWidget {
  const _XnaFeedBody(this.controller);
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomInset = Mv2PageScaffold.bottomContentInset(context);
    Future<void> refresh() {
      Mv2Analytics.logFeedRefresh(tab: 'vxna');
      return ref.refresh(xnaFeedProvider.future);
    }

    ref.listen(xnaFeedProvider, (p, n) => mv2ToastLoadError(context, p, n));

    return ref
        .watch(xnaFeedProvider)
        .when(
          skipLoadingOnReload: true,
          data: (entries) {
            if (entries.isEmpty) {
              return Mv2RefreshableFill(
                onRefresh: refresh,
                child: const Mv2StateView(kind: Mv2StateKind.empty),
              );
            }
            return Mv2Refreshable(
              onRefresh: refresh,
              child: ListView.separated(
                key: const PageStorageKey<String>('home-feed-vxna'),
                controller: controller,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  Mv2Spacing.pageNarrow,
                  0,
                  Mv2Spacing.pageNarrow,
                  bottomInset,
                ),
                itemCount: entries.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: Mv2Spacing.x3),
                itemBuilder: (context, index) => XnaItem(entry: entries[index]),
              ),
            );
          },
          loading: () => Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: const TopicListSkeleton(),
          ),
          error: (_, _) => Mv2RefreshableFill(
            onRefresh: refresh,
            child: Mv2StateView(
              kind: Mv2StateKind.error,
              actionLabel: '重试',
              onAction: () => ref.invalidate(xnaFeedProvider),
            ),
          ),
        );
  }
}
