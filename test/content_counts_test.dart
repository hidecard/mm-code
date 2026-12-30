import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards the numbers quoted in README/release notes: 380 lessons and
/// 1,120 exercises across the bundled packs. Update README.md and this
/// test together when content grows.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int countKey(Object? node, String key) {
    if (node is Map) {
      var total = 0;
      node.forEach((k, v) {
        if (k == key && v is List) total += v.length;
        total += countKey(v, key);
      });
      return total;
    }
    if (node is List) {
      return node.fold(0, (sum, e) => sum + countKey(e, key));
    }
    return 0;
  }

  Future<Object?> loadPack(String name) async {
    final raw = await rootBundle.loadString('assets/content/$name.json');
    return jsonDecode(raw);
  }

  test('bundled content counts match README (380 lessons, 1120 exercises)',
      () async {
    const expectedExercises = {
      'python': 300,
      'javascript': 220,
      'html': 160,
      'sql': 190,
      'react': 100,
      'vue': 100,
      'vite': 50,
    };
    var total = 0;
    for (final entry in expectedExercises.entries) {
      final pack = await loadPack(entry.key);
      final count = countKey(pack, 'exercises');
      expect(count, entry.value, reason: '${entry.key} exercise count');
      total += count;
    }
    expect(total, 1120);

    final lessons = await loadPack('lessons');
    expect(countKey(lessons, 'lessons'), 380);
  });
}
