class VerseModel {
  final String reference; // e.g., "Psalm 118:24"
  final String text;
  final String translation; // e.g., "NABRE"
  final String? category; // optional user tag/category

  VerseModel({
    required this.reference,
    required this.text,
    required this.translation,
    this.category,
  });

  factory VerseModel.fromJson(Map<String, dynamic> json) {
    final reference = json['reference'] as String? ?? json['ref'] as String? ?? 'Unknown';
    final text = json['text'] as String? ?? json['content'] as String? ?? '';
    final translation = json['translation'] as String? ?? json['translationName'] as String? ?? '';
    final category = json['category'] as String?;
    return VerseModel(
      reference: reference,
      text: text,
      translation: translation.isNotEmpty ? translation : 'N/A',
      category: category,
    );
  }

  Map<String, dynamic> toJson() => {
        'reference': reference,
        'text': text,
        'translation': translation,
        'category': category,
      };
}

