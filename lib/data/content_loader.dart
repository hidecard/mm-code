import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';

/// Content pack assets shipped with the app (the real 460-exercise packs;
/// also listed in pubspec.yaml assets).
const List<String> kContentPackAssets = [
  'assets/content/python.json',
  'assets/content/javascript.json',
  'assets/content/html.json',
  'assets/content/sql.json',
];

/// Load every pack. A broken pack is skipped and logged, never a crash.
Future<List<ContentPack>> loadContentPacks() async {
  final packs = <ContentPack>[];
  for (final asset in kContentPackAssets) {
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
  return packs;
}
