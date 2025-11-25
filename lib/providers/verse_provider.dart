import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/verse_model.dart';
import '../services/bible_service.dart';

final bibleServiceProvider = Provider<BibleService>((ref) => BibleService());

final randomVerseProvider = FutureProvider.family<VerseModel, String?>((ref, category) async {
  final service = ref.watch(bibleServiceProvider);
  return service.fetchRandomVerse(category: category);
});


