class AlarmModel {
  final int id;
  DateTime time;
  bool enabled;
  String label;
  List<int> repeatDays; // 0=Mon ... 6=Sun
  int snoozeMinutes;
  String? customTonePath;

  AlarmModel({
    required this.id,
    required this.time,
    required this.enabled,
    required this.label,
    required this.repeatDays,
    required this.snoozeMinutes,
    this.customTonePath,
  });
}

