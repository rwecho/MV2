import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/cache_database.dart';

/// Reply count at last opening and actual visible floor are independent:
/// a threaded conversation can display #135 right below #2.
typedef ReadingMark = ({int floor, int count});

class ReadingProgress extends Notifier<Map<int, ReadingMark>> {
  static const _key = 'mv2.reading.v1';
  late Future<SharedPreferences?> _ready;
  @override
  Map<int, ReadingMark> build() {
    _ready = _load();
    return {};
  }

  Future<SharedPreferences?> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final result = <int, ReadingMark>{};
      for (final line in prefs.getStringList(_key) ?? const <String>[]) {
        final parts = line.split(',').map(int.tryParse).toList();
        if (parts case [final int id, final int floor, final int count]) {
          if (id > 0 && floor >= 0 && count >= 0) {
            result[id] = (floor: floor, count: count);
          }
        }
      }
      if (ref.mounted) state = result;
      return prefs;
    } catch (_) {
      return null;
    }
  }

  Future<void> record(int id, int count, {int? floor}) async {
    final prefs = await _ready;
    if (!ref.mounted) return;
    final previous = state[id];
    final mark = (floor: floor ?? previous?.floor ?? 0, count: count);
    if (previous == mark && state.keys.lastOrNull == id) return;
    final next = {...state}..remove(id);
    next[id] = mark;
    while (next.length > CacheDatabase.historyLimit) {
      next.remove(next.keys.first);
    }
    await _save(prefs, next);
  }

  Future<void> forget([int? id]) async {
    final prefs = await _ready;
    if (!ref.mounted) return;
    await _save(prefs, id == null ? {} : ({...state}..remove(id)));
  }

  Future<void> _save(
    SharedPreferences? prefs,
    Map<int, ReadingMark> next,
  ) async {
    state = next;
    try {
      await prefs?.setStringList(_key, [
        for (final e in next.entries)
          '${e.key},${e.value.floor},${e.value.count}',
      ]);
    } catch (_) {
      /* History is best effort; keep the in-memory marks. */
    }
  }
}

final readingProgressProvider =
    NotifierProvider<ReadingProgress, Map<int, ReadingMark>>(
      ReadingProgress.new,
    );
