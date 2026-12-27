import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../ui/components/mv2_page_header.dart';
import '../../../ui/components/mv2_page_scaffold.dart';
import '../../nodes/application/nodes_providers.dart';
import '../application/feed_layout.dart';

class FeedLayoutPage extends ConsumerStatefulWidget {
  const FeedLayoutPage({super.key});
  @override
  ConsumerState<FeedLayoutPage> createState() => _FeedLayoutPageState();
}

class _FeedLayoutPageState extends ConsumerState<FeedLayoutPage> {
  late final _sections = ref.read(feedLayoutProvider).sections.toList();
  late String? _start = ref.read(feedLayoutProvider).start;
  bool _saving = false;
  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(feedLayoutProvider.notifier)
          .save(FeedLayout(List.unmodifiable(_sections), start: _start));
      if (mounted) context.pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
    }
  }

  Future<void> _add() async {
    final picked = await showModalBottomSheet<FeedSection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _SectionPicker({for (final s in _sections) s.id}),
    );
    if (picked != null && mounted) setState(() => _sections.add(picked));
  }

  @override
  Widget build(BuildContext context) => Mv2PageScaffold(
    header: Mv2SecondaryHeader(title: '首页分类', onBack: () => context.pop()),
    child: SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: DropdownButtonFormField<String>(
              key: ValueKey(_start),
              initialValue: _start ?? '',
              decoration: const InputDecoration(labelText: '启动时打开'),
              items: [
                const DropdownMenuItem(value: '', child: Text('上次浏览的分类')),
                for (final s in _sections)
                  DropdownMenuItem(value: s.id, child: Text(s.label)),
              ],
              onChanged: (v) => setState(() => _start = v == '' ? null : v),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _sections.length,
              onReorderItem: (a, b) =>
                  setState(() => _sections.insert(b, _sections.removeAt(a))),
              itemBuilder: (context, i) => ListTile(
                key: ValueKey(_sections[i].id),
                leading: IconButton(
                  tooltip: '隐藏',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _sections.length == 1
                      ? null
                      : () => setState(() {
                          if (_sections.removeAt(i).id == _start) _start = null;
                        }),
                ),
                title: Text(_sections[i].label),
                trailing: ReorderableDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add),
                  label: const Text('添加分类或节点'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('保存'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _SectionPicker extends ConsumerStatefulWidget {
  const _SectionPicker(this.existing);
  final Set<String> existing;
  @override
  ConsumerState<_SectionPicker> createState() => _SectionPickerState();
}

class _SectionPickerState extends ConsumerState<_SectionPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final nodes = ref.watch(nodesProvider);
    final labels = <String>{};
    final duplicates = <String>{};
    final options = <FeedSection>[];
    void add(FeedSection section, [List<String> aliases = const []]) {
      final label = section.label;
      if (widget.existing.contains(section.id)) return;
      if (label.toLowerCase().contains(query) ||
          section.id.toLowerCase().contains(query) ||
          aliases.any((tag) => tag.toLowerCase().contains(query))) {
        if (section.tab == null && !labels.add(label)) duplicates.add(label);
        options.add(section);
      }
    }

    for (final tab in FeedSection.defaults) {
      add(tab);
    }
    for (final node in nodes.value ?? []) {
      add(FeedSection('node:${node.key}', node.name), node.tags);
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: '搜索隐藏分类或节点',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) =>
                    setState(() => query = v.trim().toLowerCase()),
              ),
            ),
            if (nodes.isLoading) const LinearProgressIndicator(),
            if (nodes.hasError)
              TextButton(
                onPressed: () => ref.invalidate(nodesProvider),
                child: const Text('重新加载节点'),
              ),
            Expanded(
              child: options.isEmpty
                  ? Center(
                      child: Text(
                        nodes.isLoading
                            ? '正在加载节点…'
                            : nodes.hasError
                            ? '节点加载失败'
                            : '没有匹配的分类或节点',
                      ),
                    )
                  : ListView.builder(
                      itemCount: options.length,
                      itemBuilder: (context, i) {
                        final s = options[i];
                        return ListTile(
                          title: Text(s.label),
                          subtitle: s.tab != null
                              ? const Text('首页分类')
                              : duplicates.contains(s.label)
                              ? Text(s.node)
                              : null,
                          trailing: const Icon(Icons.add),
                          onTap: () => Navigator.pop(context, s),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
