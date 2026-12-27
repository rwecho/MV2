import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/data/home_tab.dart';

class FeedSection {
  const FeedSection(this.id, this.label);
  final String id;
  final String label;
  HomeTab? get tab => HomeTab.fromName(id);
  String get node => id.substring(5);
  static final defaults = [
    for (final t in HomeTab.values) FeedSection(t.name, t.label),
  ];
}

class FeedLayout {
  const FeedLayout(this.sections, {this.start});
  final List<FeedSection> sections;
  final String? start;
  static FeedLayout decode(String? raw) {
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map;
        final sections = <String, FeedSection>{};
        for (final entry in json['sections'] as List) {
          final id = entry[0] as String;
          final tab = HomeTab.fromName(id);
          if (tab != null) {
            sections[id] = FeedSection(id, tab.label);
          } else if (RegExp(r'^node:[a-zA-Z0-9_-]+$').hasMatch(id)) {
            sections[id] = FeedSection(id, entry[1] as String);
          }
        }
        final start = json['start'];
        if (sections.isNotEmpty) {
          return FeedLayout(
            sections.values.toList(),
            start: sections.containsKey(start) ? start : null,
          );
        }
      } catch (_) {
        /* Ignore damaged local preferences. */
      }
    }
    return FeedLayout(FeedSection.defaults);
  }

  String encode() => jsonEncode({
    'sections': [
      for (final t in sections) [t.id, t.label],
    ],
    'start': start,
  });
}

class FeedLayoutController extends Notifier<FeedLayout> {
  static const key = 'mv2.feed.layout';
  String? last;
  bool _changed = false;
  Future<void> remember(String id) async {
    last = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mv2.feed.last', id);
  }

  @override
  FeedLayout build() {
    Future.microtask(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!ref.mounted || _changed) return;
        last ??= prefs.getString('mv2.feed.last');
        final raw = prefs.getString(key);
        if (raw != null || last != null) state = FeedLayout.decode(raw);
      } catch (_) {
        /* the default layout still works */
      }
    });
    return FeedLayout(FeedSection.defaults);
  }

  Future<void> save(FeedLayout layout) async {
    if (layout.sections.isEmpty) throw ArgumentError('至少保留一个分类');
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key, layout.encode())) {
      throw StateError('无法保存分类');
    }
    _changed = true;
    if (ref.mounted) state = layout;
  }
}

final feedLayoutProvider = NotifierProvider<FeedLayoutController, FeedLayout>(
  FeedLayoutController.new,
);
