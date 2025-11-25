import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/alarm_model.dart';
import '../providers/alarm_provider.dart';
import 'add_alarm_screen.dart';
import '../theme.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _formatTime(DateTime t) => "${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}";
  String _hourMinute(DateTime t) {
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final minute = t.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
  String _amPm(DateTime t) => t.hour >= 12 ? 'PM' : 'AM';
  String _dayName(int d) {
    const names = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
    if (d < 0 || d > 6) return '';
    return names[d];
  }

  @override
  Widget build(BuildContext context) {
    final alarms = ref.watch(alarmsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('CoramDeo'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.brightness_6),
            onPressed: () => ref.read(themeModeProvider.notifier).setMode(ThemeMode.system),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              // ...existing code...
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'test', child: Text('Schedule test alarm (10s)')),
              const PopupMenuItem(value: 'dump', child: Text('Dump persisted/pending alarms')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(0),
        children: [
          // ...existing code...
          Padding(
            padding: const EdgeInsets.all(16),
            child: Card(
              elevation: 4,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              color: Colors.blueGrey[50],
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Image.asset(
                          'assets/app_icon.png',
                          width: 32,
                          height: 32,
                        ),
                        const SizedBox(width: 12),
                        Text('Your Reminder Before God', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('Manage your Bible-based alarms and daily verses.', style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 8),
                    Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total alarms: ${alarms.length}', style: Theme.of(context).textTheme.bodyLarge),
                        ElevatedButton.icon(
                          onPressed: () async {
                            final navigator = Navigator.of(context);
                            final newAlarm = await navigator.push<AlarmModel>(
                              MaterialPageRoute(builder: (_) => const AddAlarmScreen()),
                            );
                            if (!mounted) return;
                            if (newAlarm != null) ref.read(alarmsProvider.notifier).add(newAlarm);
                          },
                          icon: const Icon(Icons.add),
                          label: const Text('Add Alarm'),
                          style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Divider(thickness: 1.2),
          ),
          ...alarms.isEmpty
              ? [
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(child: Text('No alarms set yet.', style: Theme.of(context).textTheme.titleMedium)),
                  ),
                ]
              : alarms.asMap().entries.map((entry) {
                  final i = entry.key;
                  final a = entry.value;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeInOut,
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Card(
                      elevation: 3,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
                        leading: CircleAvatar(
                          radius: 28,
                          backgroundColor: a.enabled ? Colors.deepPurple[100] : Colors.grey[300],
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.alarm, color: a.enabled ? Colors.deepPurple : Colors.grey, size: 22),
                              Text(
                                _hourMinute(a.time),
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                _amPm(a.time),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        title: Text(
                          a.label.isEmpty ? _formatTime(a.time) : a.label,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.repeat, size: 18, color: Colors.deepPurple),
                                const SizedBox(width: 4),
                                Text(a.repeatDays.isEmpty ? 'Once' : a.repeatDays.map((d) => _dayName(d)).join(', ')),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(Icons.snooze, size: 18, color: Colors.blueGrey),
                                const SizedBox(width: 4),
                                Text('Snooze: ${a.snoozeMinutes} min'),
                              ],
                            ),
                          ],
                        ),
                        trailing: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: a.enabled,
                              onChanged: (v) => ref.read(alarmsProvider.notifier).toggle(i, v),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (v) async {
                                final navigator = Navigator.of(context);
                                final messenger = ScaffoldMessenger.of(context);
                                if (v == 'edit') {
                                  final edited = await navigator.push<AlarmModel>(
                                    MaterialPageRoute(builder: (_) => AddAlarmScreen(existing: a)),
                                  );
                                  if (!mounted) return;
                                  if (edited != null) ref.read(alarmsProvider.notifier).updateAt(i, edited);
                                } else if (v == 'delete') {
                                  final ok = await showDialog<bool>(
                                    context: navigator.context,
                                    builder: (c) => AlertDialog(
                                      title: const Text('Delete alarm?'),
                                      content: const Text('Are you sure you want to delete this alarm?'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                                        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                                      ],
                                    ),
                                  );
                                  if (!mounted) return;
                                  if (ok == true) ref.read(alarmsProvider.notifier).removeAt(i);
                                } else if (v == 'snooze') {
                                  await ref.read(alarmsProvider.notifier).snooze(i);
                                  if (!mounted) return;
                                  messenger.showSnackBar(const SnackBar(content: Text('Snoozed')));
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                                const PopupMenuItem(value: 'snooze', child: Text('Snooze now')),
                                const PopupMenuItem(value: 'delete', child: Text('Delete')),
                              ],
                            ),
                          ],
                        ),
                        onTap: () async {
                          final navigator = Navigator.of(context);
                          final edited = await navigator.push<AlarmModel>(
                            MaterialPageRoute(builder: (_) => AddAlarmScreen(existing: a)),
                          );
                          if (!mounted) return;
                          if (edited != null) ref.read(alarmsProvider.notifier).updateAt(i, edited);
                        },
                      ),
                    ),
                  );
                }).toList(),
        ],
      ),
    );

// ...existing code...
}
}