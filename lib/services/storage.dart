import 'package:hive_flutter/hive_flutter.dart';

class StorageService {
  static const String alarmsBox = 'alarms_box';

  static Future<void> init() async {
    await Hive.initFlutter();
    await Hive.openBox(alarmsBox);
  }

  static Box box() => Hive.box(alarmsBox);
}
