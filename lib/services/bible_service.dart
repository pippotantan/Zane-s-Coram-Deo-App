import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import '../models/verse_model.dart';

class BibleService {
  BibleService({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        _baseUrl = baseUrl ?? 'https://beta.ourmanna.com/api/v1/get/?format=json';

  final http.Client _client;
  final String _baseUrl;
  final Random _rng = Random();

  Future<VerseModel> fetchRandomVerse({String? category}) async {
    try {
      final uri = Uri.parse(_baseUrl);
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final item = data['verse'] ?? data['data']?['verse'] ?? data['data']?['verse']['details'];
        final text = item?['text'] ?? item?['verse'] ?? '';
        final reference = item?['reference'] ?? item?['display_ref'] ?? 'Unknown';
        if (text is String && text.isNotEmpty) {
          return VerseModel(reference: reference, text: text, translation: 'NABRE', category: category);
        }
      }
      return _randomOffline(category: category);
    } catch (_) {
      return _randomOffline(category: category);
    }
  }

  Future<VerseModel> _randomOffline({String? category}) async {
    final jsonStr = await rootBundle.loadString('lib/data/offline_verses.json');
    final data = jsonDecode(jsonStr) as Map<String, dynamic>;
    final verses = (data['verses'] as List).cast<Map<String, dynamic>>();
    final filtered = category == null
        ? verses
        : verses.where((v) => (v['category'] as String?)?.toLowerCase() == category.toLowerCase()).toList();
    final list = filtered.isNotEmpty ? filtered : verses;
    final pick = list[_rng.nextInt(list.length)];
    return VerseModel(
      reference: pick['reference'] as String,
      text: pick['text'] as String,
      translation: pick['translation'] as String? ?? 'NABRE',
      category: pick['category'] as String?,
    );
  }
}


