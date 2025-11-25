import 'package:hive/hive.dart';
import 'alarm_model.dart';
import 'verse_model.dart';

class AlarmModelAdapter extends TypeAdapter<AlarmModel> {
  @override
  final int typeId = 0;

  @override
  AlarmModel read(BinaryReader reader) {
    final id = reader.readInt();
    final timeMillis = reader.readInt();
    final enabled = reader.readBool();
    final label = reader.readString();
    final repeatLen = reader.readInt();
    final repeatDays = <int>[];
    for (var i = 0; i < repeatLen; i++) {
      repeatDays.add(reader.readInt());
    }
    final snoozeMinutes = reader.readInt();
    final hasTone = reader.readBool();
    final customTonePath = hasTone ? reader.readString() : null;
    return AlarmModel(
      id: id,
      time: DateTime.fromMillisecondsSinceEpoch(timeMillis),
      enabled: enabled,
      label: label,
      repeatDays: repeatDays,
      snoozeMinutes: snoozeMinutes,
      customTonePath: customTonePath,
    );
  }

  @override
  void write(BinaryWriter writer, AlarmModel obj) {
    writer.writeInt(obj.id);
    writer.writeInt(obj.time.millisecondsSinceEpoch);
    writer.writeBool(obj.enabled);
    writer.writeString(obj.label);
    writer.writeInt(obj.repeatDays.length);
    for (final d in obj.repeatDays) {
      writer.writeInt(d);
    }
    writer.writeInt(obj.snoozeMinutes);
    writer.writeBool(obj.customTonePath != null);
    if (obj.customTonePath != null) writer.writeString(obj.customTonePath!);
  }
}

class VerseModelAdapter extends TypeAdapter<VerseModel> {
  @override
  final int typeId = 1;

  @override
  VerseModel read(BinaryReader reader) {
    final reference = reader.readString();
    final text = reader.readString();
    final translation = reader.readString();
    final hasCategory = reader.readBool();
    final category = hasCategory ? reader.readString() : null;
    return VerseModel(reference: reference, text: text, translation: translation, category: category);
  }

  @override
  void write(BinaryWriter writer, VerseModel obj) {
    writer.writeString(obj.reference);
    writer.writeString(obj.text);
    writer.writeString(obj.translation);
    writer.writeBool(obj.category != null);
    if (obj.category != null) writer.writeString(obj.category!);
  }
}
