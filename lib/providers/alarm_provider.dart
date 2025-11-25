import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/alarm_model.dart';
import '../services/alarm_service.dart';
import 'package:hive/hive.dart';

final alarmsProvider = NotifierProvider<AlarmsNotifier, List<AlarmModel>>(AlarmsNotifier.new);

class AlarmsNotifier extends Notifier<List<AlarmModel>> {
  @override
  List<AlarmModel> build() {
    // On provider build, trigger monthly verse refresh (removed: updateCachedVersesIfNeeded)
    // start with an empty list; load persisted alarms asynchronously
    _loadFromBox();
    return const [];
  }

  Future<void> _loadFromBox() async {
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      final items = box.values.toList();
      if (items.isNotEmpty) {
        // Set state to persisted alarms
        state = List<AlarmModel>.from(items);
        // Reschedule any enabled alarms (ensure they are scheduled after app start)
        for (final a in state) {
          if (a.enabled) {
            try {
              AlarmService.scheduleAlarm(a.id, a.time);
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  void add(AlarmModel alarm) {
    // Schedule the alarm when added (generate id if not provided)
    state = [...state, alarm];
    // persist
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      box.put(alarm.id, alarm);
    } catch (_) {}
    if (alarm.enabled) {
      try {
        AlarmService.scheduleAlarm(alarm.id, alarm.time);
      } catch (_) {
        // ignore scheduling failures
      }
    }
  }

  /// Update an existing alarm at [index] with [updated]. Persists and
  /// reschedules if enabled.
  void updateAt(int index, AlarmModel updated) {
    final copy = [...state];
    final old = copy[index];
    // cancel old schedule
    try {
      AlarmService.cancelAlarm(old.id);
    } catch (_) {}
    copy[index] = updated;
    state = copy;
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      box.put(updated.id, updated);
    } catch (_) {}
    if (updated.enabled) {
      try {
        AlarmService.scheduleAlarm(updated.id, updated.time);
      } catch (_) {}
    }
  }

  /// Snooze the alarm at [index] using its configured snoozeMinutes.
  Future<void> snooze(int index) async {
    final a = state[index];
    try {
      await AlarmService.scheduleSnooze(a.id, a.snoozeMinutes);
    } catch (_) {}
  }

  void removeAt(int index) {
    final copy = [...state];
    final removed = copy.removeAt(index);
    state = copy;
    try {
      AlarmService.cancelAlarm(removed.id);
    } catch (_) {}
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      box.delete(removed.id);
    } catch (_) {}
  }

  void toggle(int index, bool enabled) {
    final copy = [...state];
    final a = copy[index];
    copy[index] = AlarmModel(
      id: a.id,
      time: a.time,
      enabled: enabled,
      label: a.label,
      repeatDays: a.repeatDays,
      snoozeMinutes: a.snoozeMinutes,
      customTonePath: a.customTonePath,
    );
    state = copy;
    // Schedule or cancel based on new state
    try {
      if (enabled) {
        AlarmService.scheduleAlarm(a.id, a.time);
      } else {
        AlarmService.cancelAlarm(a.id);
      }
    } catch (_) {}
    // persist updated alarm
    try {
      final box = Hive.box<AlarmModel>('alarmsBox');
      box.put(copy[index].id, copy[index]);
    } catch (_) {}
  }
}


