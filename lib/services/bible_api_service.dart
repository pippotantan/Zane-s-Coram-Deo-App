
  import 'dart:convert';
  import 'package:http/http.dart' as http;
  import '../models/verse_model.dart';
  import 'package:hive/hive.dart';

class BibleApiService {
  // Bible.org API endpoint (no API key required)
  static const String baseUrl = 'https://labs.bible.org/api/?type=json&passage=';

  /// Update the offline cache with at least [target] unique verses from the API. Only updates if last update was over [maxAge] ago.
  static Future<void> updateOfflineCache({int target = 200, Duration maxAge = const Duration(days: 7)}) async {
    final metaBox = Hive.box('metaBox');
    final lastMs = metaBox.get('versesLastUpdated') as int?;
    if (lastMs != null) {
      final last = DateTime.fromMillisecondsSinceEpoch(lastMs);
      if (DateTime.now().difference(last) < maxAge) return; // recently updated
 
    }
    final versesBox = Hive.box<VerseModel>('versesBox');
    final fetched = <String, VerseModel>{};
    // Use a set of references to fetch a variety of verses
    final references = [
      'John 3', 'Romans 8', 'Psalm 23', 'Proverbs 3', 'Philippians 4', 'Genesis 1', 'Matthew 5', 'Isaiah 40', '1 Corinthians 13', 'James 1',
      'Luke 6', 'Mark 10', 'Hebrews 11', 'Ephesians 2', 'Galatians 5', 'Colossians 3', '1 Peter 5', '2 Timothy 1', 'Revelation 21', 'Acts 2',
      'Joshua 1', 'Micah 6', 'John 14', 'Romans 12', 'Psalm 91', 'Proverbs 16', 'Matthew 6', 'Isaiah 41', '1 John 4', 'James 4',
    ];
    for (final ref in references) {
      try {
        final verses = await BibleApiService.fetchVerses(ref);
        for (final v in verses) {
          if (fetched.length >= target) break;
          // Use reference+text as unique key
          final key = v.reference + v.text;
          if (!fetched.containsKey(key)) {
            fetched[key] = v;
          }
        }
      } catch (_) {}
      if (fetched.length >= target) break;
    }
    // If not enough, try to fill with more random references
    while (fetched.length < target) {
      final moreRefs = [
        'John 1', 'Romans 5', 'Psalm 27', 'Proverbs 18', 'Matthew 7', 'Isaiah 43', '1 Corinthians 15', 'James 2', 'Luke 12', 'Mark 9',
      ];
      for (final ref in moreRefs) {
        try {
          final verses = await BibleApiService.fetchVerses(ref);
          for (final v in verses) {
            if (fetched.length >= target) break;
            final key = v.reference + v.text;
            if (!fetched.containsKey(key)) {
              fetched[key] = v;
            }
          }
        } catch (_) {}
        if (fetched.length >= target) break;
      }
    }
    // Save to Hive
    await versesBox.clear();
    for (final v in fetched.values) {
      versesBox.add(v);
    }
    metaBox.put('versesLastUpdated', DateTime.now().millisecondsSinceEpoch);
  }

  /// Fetch specific verse(s) by reference, e.g. "John 3:16" or "John 3:16-18;Romans 8:28"
  static Future<List<VerseModel>> fetchVerses(String reference) async {
    final uri = Uri.parse('$baseUrl${Uri.encodeComponent(reference)}');
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is List) {
        return data.map<VerseModel>((v) => VerseModel(
          reference: (v['bookname'] ?? '') + ' ' + (v['chapter']?.toString() ?? '') + ':' + (v['verse']?.toString() ?? ''),
          text: v['text'] ?? '',
          translation: 'Bible.org',
        )).toList();
      }
    }
    throw Exception('Bible API error: unable to fetch verse(s)');
  }

  /// Fetch a random verse, using API if online, otherwise fallback to Hive offline cache.
  static Future<VerseModel> randomVerse() async {
    try {
      // Try online first
      final references = [
        'John 3:16', 'Romans 8:28', 'Psalm 23:1', 'Proverbs 3:5', 'Philippians 4:13',
        'Genesis 1:1', 'Matthew 5:9', 'Isaiah 40:31', '1 Corinthians 13:4', 'James 1:5',
      ];
      references.shuffle();
      final result = await BibleApiService.fetchVerses(references.first);
      if (result.isNotEmpty) return result.first;
    } catch (_) {
      // ignore and fallback to offline
    }
    // Offline fallback
    try {
      final box = Hive.box<VerseModel>('versesBox');
      if (box.isNotEmpty) {
        final verses = box.values.toList();
        verses.shuffle();
        return verses.first;
      }
    } catch (_) {}
    // If all else fails, throw
    throw Exception('No verse available (online or offline)');
  }
}
