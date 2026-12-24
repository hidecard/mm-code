import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';

/// Content pack assets shipped with the app (also listed in
/// pubspec.yaml assets as the whole assets/content/ folder).
/// Counts are dynamic — nothing hardcodes an exercise total, so
/// content v2 (840 exercises) needs no code change.
const List<String> kContentPackAssets = [
  'assets/content/python.json',
  'assets/content/javascript.json',
  'assets/content/html.json',
  'assets/content/sql.json',
];

/// Lessons asset (content v2). May be absent in older builds —
/// the loader then returns an empty list and the Learn tab shows
/// an empty state instead of crashing.
const String kLessonsAsset = 'assets/content/lessons.json';

/// Every JSON asset under assets/content/ except lessons.json, so
/// extra/updated pack files dropped in by a content update are
/// picked up without a code change. Falls back to the known four.
Future<List<String>> _packAssetPaths() async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = manifest
        .listAssets()
        .where((p) =>
            p.startsWith('assets/content/') &&
            p.endsWith('.json') &&
            p != kLessonsAsset)
        .toList()
      ..sort((a, b) {
        int rank(String p) {
          final i = kContentPackAssets.indexOf(p);
          return i < 0 ? kContentPackAssets.length : i;
        }

        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.compareTo(b);
      });
    if (paths.isNotEmpty) return paths;
  } catch (e) {
    debugPrint('Mm Code: asset manifest unavailable, using known packs: $e');
  }
  return kContentPackAssets;
}

/// Load every pack, merged per language. A broken pack is skipped
/// and logged, never a crash.
Future<List<ContentPack>> loadContentPacks() async {
  final packs = <ContentPack>[];
  for (final asset in await _packAssetPaths()) {
    try {
      final text = await rootBundle.loadString(asset);
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        packs.add(ContentPack.fromJson(decoded));
      } else {
        debugPrint('Mm Code: content pack $asset is not a JSON object');
      }
    } catch (e) {
      debugPrint('Mm Code: could not load content pack $asset: $e');
    }
  }
  return mergeContentPacks(packs);
}

/// Load lessons.json if present; absent/broken -> empty list.
Future<List<Lesson>> loadLessons() async {
  try {
    final text = await rootBundle.loadString(kLessonsAsset);
    return parseLessons(jsonDecode(text));
  } catch (e) {
    debugPrint('Mm Code: no lessons asset loaded: $e');
    return const [];
  }
}
