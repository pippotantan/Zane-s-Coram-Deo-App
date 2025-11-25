import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screens/home_screen.dart';
import 'screens/add_alarm_screen.dart';
import 'screens/alarm_ringing_screen.dart';
import 'screens/verse_display_screen.dart';
import 'theme.dart';

class CoramDeoApp extends ConsumerWidget {
  final GlobalKey<NavigatorState>? navigatorKey;
  const CoramDeoApp({super.key, this.navigatorKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final useDarkTheme = ref.watch(themeModeProvider) == ThemeMode.dark;
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Coram Deo',
      theme: lightThemeData,
      darkTheme: darkThemeData,
      themeMode: useDarkTheme ? ThemeMode.dark : ThemeMode.light,
      routes: {
        '/': (_) => const HomeScreen(),
        AddAlarmScreen.routeName: (_) => const AddAlarmScreen(),
        AlarmRingingScreen.routeName: (_) => const AlarmRingingScreen(),
        '/verse': (_) => const VerseDisplayScreen(),
      },
    );
  }
}

