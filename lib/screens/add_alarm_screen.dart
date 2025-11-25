import 'package:flutter/material.dart';
import '../models/alarm_model.dart';
import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'dart:io' show Platform, File;
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/services.dart' show PlatformException, MethodChannel;
import 'package:just_audio/just_audio.dart';

// Global guard to prevent multiple simultaneous file picker requests
// across widget instances / rapid taps. Using a module-level flag
// ensures only one picker runs at a time.
bool _filePickerInProgress = false;

// Method channel used for a few native helpers (Android cache-copy for content:// URIs)
const MethodChannel _platform = MethodChannel('coram_deo/platform');
class AddAlarmScreen extends StatefulWidget {
  static const routeName = '/add';
  final AlarmModel? existing;
  const AddAlarmScreen({super.key, this.existing});

  @override
  State<AddAlarmScreen> createState() => _AddAlarmScreenState();
}

class _AddAlarmScreenState extends State<AddAlarmScreen> {
  TimeOfDay _time = TimeOfDay.now();
  final TextEditingController _labelCtrl = TextEditingController();
  final Set<int> _repeatDays = {};
  bool _enabled = true;
  int _snoozeMinutes = 5;
  String? _customTonePath;
  bool _useDefaultTone = true;
  bool _isPicking = false;
  late final AudioPlayer _player;
  bool _isPlaying = false;
  bool _permissionRequested = false; // avoid repeated permission prompts

  @override
  void dispose() {
    _player.dispose();
    _labelCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _time = TimeOfDay(hour: e.time.hour, minute: e.time.minute);
      _labelCtrl.text = e.label;
      _repeatDays.addAll(e.repeatDays);
      _enabled = e.enabled;
      _snoozeMinutes = e.snoozeMinutes;
      _customTonePath = e.customTonePath;
      _useDefaultTone = (e.customTonePath == null);
    }
    _player = AudioPlayer();
    _player.playerStateStream.listen((ps) {
      final playing = ps.playing && ps.processingState != ProcessingState.completed;
      if (mounted) setState(() => _isPlaying = playing);
    });

    // If we're already in custom tone mode for an existing alarm, pre-request permissions
    if (!_useDefaultTone && !_permissionRequested) {
      _permissionRequested = true;
      // fire-and-forget: request permissions so the system may prompt immediately
      _ensurePickerPermissions();
    }
  }

  /// When the user toggles to choose a custom file, proactively request
  /// file/media permissions so the system dialog appears before the user
  /// taps the picker button.
  Future<void> _onChooseFileToggled() async {
    if (_permissionRequested) return;
    _permissionRequested = true;
    await _ensurePickerPermissions();
  }

  String _toneLabel() {
    if (_customTonePath == null) return 'No file selected';
    final parts = _customTonePath!.split(RegExp(r'[\\/]'));
    return parts.isNotEmpty ? parts.last : _customTonePath!;
  }

  /// Ensure the app has the appropriate permission to open the file picker.
  /// Returns true when it's safe to open the picker, false otherwise.
  Future<bool> _ensurePickerPermissions() async {
    try {
      if (Platform.isAndroid) {
        // Android: newer SDKs prefer READ_MEDIA_AUDIO (API 33+), older use READ_EXTERNAL_STORAGE.
        // Try a sequence of requests to maximize compatibility across devices.
        try {
          if (await Permission.storage.isGranted) return true;
        } catch (_) {}
        try {
          if (await Permission.manageExternalStorage.isGranted) return true;
        } catch (_) {}
        try {
          final s = await Permission.storage.request();
          if (s.isGranted) return true;
        } catch (_) {}
        // Try READ_MEDIA_AUDIO if available in permission_handler on this platform/version
        try {
          final media = await Permission.audio.request();
          if (media.isGranted) return true;
        } catch (_) {}
        // If any permission is permanently denied, bail so UI can send user to settings
        try {
          if (await Permission.storage.isPermanentlyDenied) return false;
        } catch (_) {}
        return false;
      } else if (Platform.isIOS) {
        // iOS: the UIDocumentPicker (Files app) typically does not require
        // explicit media-library permissions. Avoid pre-requesting media
        // permissions which can cause confusing denials — allow the picker
        // to present directly and let the system grant access to the
        // selected file. If the user needs photos/media access for other
        // flows, handle that separately.
        return true;
      } else if (Platform.isMacOS) {
        // macOS: media/photos permissions may be required in sandboxed apps.
        try {
          if (await Permission.photos.isGranted) return true;
          final status = await Permission.photos.request();
          if (status.isGranted) return true;
          if (status.isPermanentlyDenied) return false;
        } catch (_) {}
        return false;
      }
    } catch (_) {
      // ignore permission handler errors and fall back to attempting picker
      return true;
    }
    // For other platforms (web/windows/linux) the picker usually works without runtime permission
    return true;
  }

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      appBar: AppBar(title: const Text('Add Alarm')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 3,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Alarm Time', style: Theme.of(context).textTheme.titleMedium),
                  ListTile(
                    leading: const Icon(Icons.access_time),
                    title: Text(_time.format(context)),
                    onTap: () async {
                      final picked = await showTimePicker(context: context, initialTime: _time);
                      if (picked != null) setState(() => _time = picked);
                    },
                  ),
                  const Divider(),
                  TextField(
                    controller: _labelCtrl,
                    decoration: const InputDecoration(labelText: 'Label', prefixIcon: Icon(Icons.label)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 3,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Alarm Tone', style: Theme.of(context).textTheme.titleMedium),
                  RadioListTile<bool>(
                    value: true,
                    groupValue: _useDefaultTone,
                    onChanged: (v) => setState(() => _useDefaultTone = true),
                    title: const Text('Default tone'),
                  ),
                  RadioListTile<bool>(
                    value: false,
                    groupValue: _useDefaultTone,
                    onChanged: (v) {
                      setState(() => _useDefaultTone = false);
                      _onChooseFileToggled();
                    },
                    title: const Text('Choose file...'),
                  ),
                  if (!_useDefaultTone)
                    ListTile(
                      leading: const Icon(Icons.music_note),
                      title: Text(_customTonePath == null ? 'No file selected' : _toneLabel()),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: Icon(_isPlaying ? Icons.stop : Icons.play_arrow),
                            onPressed: _customTonePath == null
                                ? null
                                : () async {
                                    final messenger = ScaffoldMessenger.of(context);
                                    try {
                                      if (_isPlaying) {
                                        await _player.stop();
                                        return;
                                      }
                                      await _player.setFilePath(_customTonePath!);
                                      await _player.play();
                                    } catch (e) {
                                      messenger.showSnackBar(const SnackBar(content: Text('Unable to play file')));
                                    }
                                  },
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _isPicking
                                ? null
                                : () async {
                                    if (_filePickerInProgress) {
                                      final messenger = ScaffoldMessenger.of(context);
                                      messenger.showSnackBar(const SnackBar(content: Text('File picker is busy. Try again.')));
                                      return;
                                    }
                                    if (_isPicking) return;
                                    _filePickerInProgress = true;
                                    _isPicking = true;
                                    if (mounted) setState(() {});
                                    final messenger = ScaffoldMessenger.of(context);
                                    try {
                                      final ok = await _ensurePickerPermissions();
                                      if (!ok) {
                                        messenger.showSnackBar(SnackBar(
                                          content: const Text('File access permission is required to pick audio files.'),
                                          action: SnackBarAction(label: 'Settings', onPressed: () => openAppSettings()),
                                        ));
                                        return;
                                      }
                                      final pickFuture = FilePicker.platform.pickFiles(type: FileType.audio, withData: true);
                                      final res = Platform.isIOS
                                          ? await pickFuture
                                          : await pickFuture.timeout(const Duration(seconds: 12));
                                      if (res != null && res.files.isNotEmpty) {
                                        final picked = res.files.first;
                                        String? finalPath = picked.path;
                                        if ((finalPath == null || finalPath.isEmpty) && Platform.isAndroid && picked.path != null && picked.path!.startsWith('content://')) {
                                          try {
                                            final copied = await _platform.invokeMethod<String>('copyContentUriToCache', {'uri': picked.path});
                                            if (copied != null && copied.isNotEmpty) {
                                              finalPath = copied;
                                            }
                                          } catch (e) {}
                                        }
                                        if ((finalPath == null || finalPath.isEmpty) && picked.bytes != null) {
                                          try {
                                            final tmpDir = await getTemporaryDirectory();
                                            final ext = picked.extension != null && picked.extension!.isNotEmpty ? '.${picked.extension}' : '';
                                            final file = File('${tmpDir.path}/${DateTime.now().millisecondsSinceEpoch}$ext');
                                            await file.writeAsBytes(picked.bytes as Uint8List);
                                            finalPath = file.path;
                                          } catch (e) {
                                            finalPath = null;
                                          }
                                        }
                                        if (finalPath != null && finalPath.isNotEmpty) {
                                          if (mounted) setState(() => _customTonePath = finalPath);
                                        } else {
                                          messenger.showSnackBar(const SnackBar(content: Text('Selected file cannot be accessed')));
                                        }
                                      } else {
                                        messenger.showSnackBar(const SnackBar(content: Text('No file selected')));
                                      }
                                    } on TimeoutException catch (_) {
                                      messenger.showSnackBar(const SnackBar(content: Text('File picker timed out')));
                                    } on PlatformException catch (e) {
                                      if (e.code == 'multiple_request') {
                                        messenger.showSnackBar(const SnackBar(content: Text('File picker is busy. Try again.')));
                                      } else {
                                        final msg = 'File pick failed: ${e.message ?? e.code}';
                                        messenger.showSnackBar(SnackBar(content: Text(msg)));
                                      }
                                    } catch (e) {
                                        messenger.showSnackBar(const SnackBar(content: Text('File pick failed')));
                                    } finally {
                                      _filePickerInProgress = false;
                                      _isPicking = false;
                                      if (mounted) setState(() {});
                                    }
                                  },
                            child: Text(_isPicking ? 'Picking...' : 'Pick'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 3,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Repeat Days', style: Theme.of(context).textTheme.titleMedium),
                  Wrap(
                    spacing: 8,
                    children: List.generate(7, (i) {
                      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
                      final selected = _repeatDays.contains(i);
                      final icons = [
                        Icons.calendar_view_day,
                        Icons.calendar_today,
                        Icons.event,
                        Icons.date_range,
                        Icons.calendar_month,
                        Icons.event_available,
                        Icons.event_note,
                      ];
                      return FilterChip(
                        avatar: Icon(icons[i], size: 18, color: selected ? Colors.deepPurple : Colors.grey),
                        label: Text(days[i]),
                        selected: selected,
                        onSelected: (v) {
                          setState(() {
                            if (v) {
                              _repeatDays.add(i);
                            } else {
                              _repeatDays.remove(i);
                            }
                          });
                        },
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 3,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Snooze & Enable', style: Theme.of(context).textTheme.titleMedium),
                  Row(children: [
                    const Text('Snooze'),
                    const SizedBox(width: 12),
                    DropdownButton<int>(
                      value: _snoozeMinutes,
                      items: [5, 10, 15, 30].map((m) => DropdownMenuItem(value: m, child: Text('$m min'))).toList(),
                      onChanged: (v) => setState(() => _snoozeMinutes = v ?? 5),
                    ),
                    const SizedBox(width: 24),
                    Switch(
                      value: _enabled,
                      onChanged: (v) => setState(() => _enabled = v),
                    ),
                    const SizedBox(width: 8),
                    const Text('Enabled'),
                  ]),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 4,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            color: Colors.blueGrey[50],
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Summary', style: Theme.of(context).textTheme.titleMedium),
                  ListTile(
                    leading: const Icon(Icons.access_time),
                    title: Text(_time.format(context)),
                    subtitle: Text('Alarm Time'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.label),
                    title: Text(_labelCtrl.text.trim().isEmpty ? 'No label' : _labelCtrl.text.trim()),
                    subtitle: Text('Label'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.repeat),
                    title: Text(_repeatDays.isEmpty ? 'No repeat' : _repeatDays.map((i) => ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'][i]).join(', ')),
                    subtitle: Text('Repeat Days'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.music_note),
                    title: Text(_useDefaultTone ? 'Default' : (_customTonePath ?? 'No file selected')),
                    subtitle: Text('Alarm Tone'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.snooze),
                    title: Text('${_snoozeMinutes} min'),
                    subtitle: Text('Snooze Duration'),
                  ),
                  ListTile(
                    leading: Icon(_enabled ? Icons.check_circle : Icons.cancel, color: _enabled ? Colors.green : Colors.red),
                    title: Text(_enabled ? 'Enabled' : 'Disabled'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () {
              final now = DateTime.now();
              var dt = DateTime(now.year, now.month, now.day, _time.hour, _time.minute);
              if (!dt.isAfter(now)) {
                dt = dt.add(const Duration(days: 1));
              }
              final model = AlarmModel(
                id: widget.existing?.id ?? DateTime.now().millisecondsSinceEpoch.remainder(1000000000),
                time: dt,
                enabled: _enabled,
                label: _labelCtrl.text.trim(),
                repeatDays: _repeatDays.toList()..sort(),
                snoozeMinutes: _snoozeMinutes,
                customTonePath: _useDefaultTone ? null : _customTonePath,
              );
              Navigator.of(context).pop(model);
            },
            icon: const Icon(Icons.save),
            label: const Text('Save'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

