import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../models/verse_model.dart';
import '../services/bible_api_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

class VerseDisplayScreen extends StatefulWidget {
  const VerseDisplayScreen({super.key});

  @override
  State<VerseDisplayScreen> createState() => _VerseDisplayScreenState();
}

class _VerseDisplayScreenState extends State<VerseDisplayScreen> {
  VerseModel? _verse;
  bool _loading = false;
  final GlobalKey _shareKey = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    var didSetFromArgs = false;
    // Normalize several possible argument shapes into a VerseModel so
    // the UI and share capture always have a complete model to work with.
    try {
      if (args is VerseModel) {
        _verse = args;
        didSetFromArgs = true;
      } else if (args is Map) {
        try {
          _verse = VerseModel.fromJson(Map<String, dynamic>.from(args));
          didSetFromArgs = true;
        } catch (_) {
          // best-effort: try to coerce common fields
          final reference = (args['reference'] ?? args['ref'] ?? '')?.toString() ?? '';
          final text = (args['text'] ?? args['verse'] ?? '')?.toString() ?? '';
          _verse = VerseModel(reference: reference, text: text, translation: (args['translation'] ?? '')?.toString() ?? '');
          didSetFromArgs = true;
        }
      } else if (args is String) {
        // Try to parse a 'Ref: body' string into a reference + text
        String reference = '';
        String body = args;
        try {
          if (args.contains(':')) {
            final idx = args.indexOf(':');
            reference = args.substring(0, idx).trim();
            body = args.substring(idx + 1).trim();
          }
        } catch (_) {}
        _verse = VerseModel(reference: reference.isNotEmpty ? reference : 'Verse', text: body, translation: '');
        didSetFromArgs = true;
      }
    } catch (_) {}

    // If no route args provided and we don't already have a verse, load random.
    if (!didSetFromArgs && _verse == null) {
      _loadRandom();
    }
    // If the verse was set from args but has empty text, load random instead
    if (didSetFromArgs && (_verse?.text.isEmpty ?? true)) {
      _loadRandom();
    }
  }

  Future<void> _loadRandom() async {
    setState(() => _loading = true);
    try {
      final v = await BibleApiService.randomVerse();
      setState(() {
        _verse = v;
      });
    } catch (_) {
      // ignore
    } finally {
      setState(() => _loading = false);
    }
  }

  void _share() {
    if (_verse == null) return;
    _captureAndShare();
  }

  Future<void> _captureAndShare() async {
    try {
      // Determine the verse to share: prefer persisted `_verse` but fall
      // back to route arguments in case the screen was navigated to
      // with an argument but `_verse` wasn't set on State for some
      // lifecycle ordering reason.
      VerseModel? verseForShare = _verse;
      final args = ModalRoute.of(context)?.settings.arguments;
      if (verseForShare == null && args != null) {
        if (args is VerseModel) {
          verseForShare = args;
        } else if (args is String) {
          // Try to parse a simple 'Ref: body' string into a VerseModel.
          String reference = '';
          String body = args;
          try {
            if (args.contains(':')) {
              final idx = args.indexOf(':');
              reference = args.substring(0, idx).trim();
              body = args.substring(idx + 1).trim();
            }
          } catch (_) {}
          verseForShare = VerseModel(reference: reference.isNotEmpty ? reference : 'Verse', text: body, translation: '');
        }
      }
      final verse = verseForShare ?? _verse; // safety alias
      // Use system fonts while rendering for capture so text is visible
      // immediately.
      await Future.delayed(const Duration(milliseconds: 50));
      await WidgetsBinding.instance.endOfFrame;

      const int maxAttempts = 6;
      const Duration attemptDelay = Duration(milliseconds: 200);
      RenderRepaintBoundary? boundary;
      for (int attempt = 0; attempt < maxAttempts; attempt++) {
        await Future.delayed(attempt == 0 ? const Duration(milliseconds: 300) : attemptDelay);
        await WidgetsBinding.instance.endOfFrame;
        boundary = _shareKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary != null && boundary.debugNeedsPaint == false && (boundary.size.width > 50 && boundary.size.height > 50)) {
          break;
        }
      }
      boundary ??= _shareKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        final installer = Platform.isAndroid
            ? 'https://play.google.com/store/apps/details?id=com.example.coram_deo'
            : 'https://apps.apple.com/app/idYOUR_APP_ID';
        final text = '${verse?.reference ?? ''}\n\n${verse?.text ?? ''}\n\n— ${verse?.translation ?? ''}\n\nLiving every moment before the face of God with Zane Coram Deo app.\nGet the app: $installer';
        SharePlus.instance.share(ShareParams(text: text));
        return;
      }

      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        final installer = Platform.isAndroid
            ? 'https://play.google.com/store/apps/details?id=com.example.coram_deo'
            : 'https://apps.apple.com/app/idYOUR_APP_ID';
        final text = '${verse?.reference ?? ''}\n\n${verse?.text ?? ''}\n\n— ${verse?.translation ?? ''}\n\nLiving every moment before the face of God with Zane Coram Deo app.\nGet the app: $installer';
        SharePlus.instance.share(ShareParams(text: text));
        return;
      }
      final bytes = byteData.buffer.asUint8List();
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/verse_share_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);

        final installer = Platform.isAndroid
          ? 'https://play.google.com/store/apps/details?id=com.example.coram_deo'
          : 'https://apps.apple.com/app/idYOUR_APP_ID';
      final shareText = '${verse?.reference ?? ''}\n\n${verse?.text ?? ''}\n\nLiving every moment before the face of God with Zane Coram Deo app.\nGet the app: $installer';

      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: shareText));
    } catch (e) {
      final installer = Platform.isAndroid
          ? 'https://play.google.com/store/apps/details?id=com.example.coram_deo'
          : 'https://apps.apple.com/app/idYOUR_APP_ID';
      final text = '${_verse?.reference ?? ''}\n\n${_verse?.text ?? ''}\n\nLiving every moment before the face of God with Zane Coram Deo app.\nGet the app: $installer';
      SharePlus.instance.share(ShareParams(text: text));
    }
  }

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      appBar: AppBar(title: const Text('Verse')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_verse != null) ...[
                    RepaintBoundary(
                      key: _shareKey,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeInOut,
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFCF5E5), Color(0xFFF6EFE8)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: const BorderRadius.all(Radius.circular(16)),
                          boxShadow: [BoxShadow(color: Color.fromRGBO(0,0,0,0.10), blurRadius: 16, offset: Offset(0, 8))],
                        ),
                        child: SizedBox(
                          height: 420,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: const BoxDecoration(
                                  color: Color.fromRGBO(255,255,255,0.95),
                                  shape: BoxShape.circle,
                                  boxShadow: [BoxShadow(color: Color.fromRGBO(0,0,0,0.08), blurRadius: 8, offset: Offset(0, 4))],
                                ),
                                padding: const EdgeInsets.all(8),
                                child: Image.asset('assets/app_icon.png', width: 48, height: 48),
                              ),
                              const SizedBox(height: 8),
                              Text(_verse?.reference ?? '',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 18, color: Colors.brown, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 8),
                              Expanded(
                                child: SingleChildScrollView(
                                  child: Text(_verse?.text ?? '',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(fontSize: 22, color: Color(0xFF2B2B2B), height: 1.3)),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Column(
                                children: [
                                  Text(
                                    'Living every moment before the face of God with Zane Coram Deo app.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF5A4A3A)),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Get the app',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 13, color: Colors.blueAccent, decoration: TextDecoration.underline),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: ElevatedButton(onPressed: _loadRandom, child: const Text('Another verse'))),
                        const SizedBox(width: 12),
                        ElevatedButton(
                          onPressed: () {
                            if (_verse?.text != null && _verse!.text.isNotEmpty) {
                              Clipboard.setData(ClipboardData(text: _verse!.text));
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Verse copied to clipboard')));
                            }
                          },
                          child: const Icon(Icons.copy),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton(
                          onPressed: () {
                            _share();
                          },
                          child: const Icon(Icons.share),
                        ),
                      ],
                    ),
                  ] else ...[
                    const Expanded(child: Center(child: Text('No verse available'))),
                  ],
                ],
              ),
      ),
    );
  }
}

