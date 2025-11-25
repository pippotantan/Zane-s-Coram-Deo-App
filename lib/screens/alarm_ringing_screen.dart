import 'dart:async';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:vibration/vibration.dart';
import 'dart:io';
import '../models/alarm_model.dart';
import '../services/alarm_service.dart';
import '../services/notification_service.dart';
import '../models/verse_model.dart';

class AlarmRingingScreen extends StatefulWidget {
  static const routeName = '/ringing';
  const AlarmRingingScreen({super.key});

  @override
  State<AlarmRingingScreen> createState() => _AlarmRingingScreenState();
}

class _AlarmRingingScreenState extends State<AlarmRingingScreen> {
  final AudioPlayer _player = AudioPlayer();
  bool _vibrating = false;
  Timer? _autoSnoozeTimer;

  AlarmModel? _alarm;
  String? _verseText;
  VerseModel? _verseModel;

  @override
  void initState() {
    super.initState();
    // Start audio/vibration after first frame so modal route args are available.
    WidgetsBinding.instance.addPostFrameCallback((_) => _startRinging());
  }

  Future<void> _startRinging() async {
    if (!mounted) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic>) {
      // expected to contain alarm and verse
      try {
        if (args['alarm'] is AlarmModel) _alarm = args['alarm'] as AlarmModel;
      } catch (_) {}
      try {
        if (args['verse'] is String) {
          _verseText = args['verse'] as String;
        } else if (args['verse'] is VerseModel) {
          _verseModel = args['verse'] as VerseModel;
          _verseText = _verseModel?.text;
        } else if (args['verse'] is Map) {
          try {
            _verseModel = VerseModel.fromJson(Map<String, dynamic>.from(args['verse']));
            _verseText = _verseModel?.text;
          } catch (_) {}
        }
      } catch (_) {}
    } else if (args is String) {
      _verseText = args;
    } else if (args is VerseModel) {
      _verseModel = args;
      _verseText = args.text;
    }

    final tonePath = _alarm?.customTonePath;
    try {
      if (tonePath != null && tonePath.isNotEmpty && File(tonePath).existsSync()) {
        await _player.setFilePath(tonePath);
      } else {
        // fallback to bundled asset
        await _player.setAsset('assets/example_alarm.mp3');
      }
      _player.setLoopMode(LoopMode.one);
      await _player.play();
    } catch (_) {
      // ignore playback errors
    }

    // Vibrate loop if available
    try {
      final hasVib = await Vibration.hasVibrator();
      if (hasVib) {
        _vibrating = true;
        Vibration.vibrate(pattern: [0, 1000, 1000], repeat: 1);
      }
    } catch (_) {}
    // Start an auto-snooze timer: if user doesn't interact within this
    // duration, schedule a snooze using the alarm's configured snoozeMinutes.
    const autoSnoozeDelay = Duration(seconds: 60);
    _autoSnoozeTimer?.cancel();
    _autoSnoozeTimer = Timer(autoSnoozeDelay, () async {
      try {
        if (_alarm?.id != null) {
          final minutes = _alarm?.snoozeMinutes ?? 5;
          await AlarmService.scheduleSnooze(_alarm!.id, minutes);
          try {
            NotificationService.instance.markRingingHandled(_alarm!.id);
          } catch (_) {}
        }
      } catch (_) {}
      await _stopRinging();
      if (mounted) Navigator.of(context).pop('auto_snooze');
    });

    setState(() {});
  }

  Future<void> _stopRinging() async {
    try {
      await _player.stop();
    } catch (_) {}
    try {
      if (_vibrating) Vibration.cancel();
    } catch (_) {}
    _autoSnoozeTimer?.cancel();
  }

  Future<void> _openVerseView() async {
    if (!mounted) return;
    // Build a minimal VerseModel if only text is available.
    final text = _verseText ?? '';
    // Try to split a reference if present (e.g. 'Psalm 118:24: text')
    String reference = '';
    String body = text;
    try {
      // If the verse contains a '—' or ':' separator with a short prefix, use it.
      if (text.contains('—')) {
        final parts = text.split('—');
        reference = parts.length > 1 ? parts.last.trim() : '';
        body = parts.first.trim();
      } else if (text.contains(':') && text.length > 40) {
        // avoid splitting times like '12:00' — only heuristic
        final idx = text.indexOf(':');
        reference = text.substring(0, idx).trim();
        body = text.substring(idx + 1).trim();
      }
    } catch (_) {}
      // If we already have a full VerseModel from the notification payload,
      // prefer that so the original metadata (translation, reference) is preserved.
      final VerseModel verse = _verseModel ?? VerseModel(reference: reference, text: body.isNotEmpty ? body : text, translation: '');
      try {
        // Stop audio/vibration and mark the ringing handled. Do NOT cancel the
        // scheduled alarm here — keep future repeats active. (Snoozes are
        // handled separately when the user explicitly snoozes.)
        await _stopRinging();
        if (!mounted) return;
        try {
          if (_alarm?.id != null) NotificationService.instance.markRingingHandled(_alarm!.id);
        } catch (_) {}
        Navigator.of(context).pushNamed('/verse', arguments: verse);
      } catch (_) {}
  }

  @override
  void dispose() {
    _stopRinging();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Parse reference and preview from verse text or model
    String reference = '';
    String preview = '';
    if (_verseModel != null) {
      reference = _verseModel!.reference;
      preview = _verseModel!.text.split(RegExp(r'[.?!]')).first.trim();
    } else if (_verseText != null && _verseText!.isNotEmpty) {
      final text = _verseText!;
      if (text.contains('—')) {
        final parts = text.split('—');
        reference = parts.length > 1 ? parts.last.trim() : '';
        preview = parts.first.trim().split(RegExp(r'[.?!]')).first.trim();
      } else if (text.contains(':') && text.length > 40) {
        final idx = text.indexOf(':');
        reference = text.substring(0, idx).trim();
        preview = text.substring(idx + 1).trim().split(RegExp(r'[.?!]')).first.trim();
      } else {
        preview = text.split(RegExp(r'[.?!]')).first.trim();
      }
    }
    if (reference.isEmpty) reference = 'Bible Verse';
    if (preview.isEmpty) preview = 'Tap to view verse';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                reference,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 24),
              GestureDetector(
                onTap: _openVerseView,
                child: Column(
                  children: [
                    Text(
                      preview,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tap to view full verse',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.primary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _openVerseView,
                      child: const Text('View'),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
              FilledButton(
                onPressed: () async {
                  await _stopRinging();
                  if (!mounted) return;
                  Navigator.of(context).pop('stop');
                  try {
                    if (_alarm?.id != null) NotificationService.instance.markRingingHandled(_alarm!.id);
                  } catch (_) {}
                },
                child: const Text('Stop'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () async {
                  await _stopRinging();
                  if (!mounted) return;
                  Navigator.of(context).pop('snooze');
                  try {
                    if (_alarm?.id != null) {
                      final minutes = _alarm?.snoozeMinutes ?? 5;
                      await AlarmService.scheduleSnooze(_alarm!.id, minutes);
                      try {
                        NotificationService.instance.markRingingHandled(_alarm!.id);
                      } catch (_) {}
                    }
                  } catch (_) {}
                },
                child: Text('Snooze ${_alarm?.snoozeMinutes ?? 5} min'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


