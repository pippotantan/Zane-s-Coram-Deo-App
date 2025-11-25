import 'package:flutter/material.dart';

class AlarmRingScreen extends StatelessWidget {
  final String reference;
  final String verseContent;

  const AlarmRingScreen({Key? key, required this.reference, required this.verseContent}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(reference, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0),
              child: Text(verseContent, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22)),
            ),
            const SizedBox(height: 40),
            ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Stop')),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: () {}, child: const Text('Snooze 5 min'))
          ],
        ),
      ),
    );
  }
}
