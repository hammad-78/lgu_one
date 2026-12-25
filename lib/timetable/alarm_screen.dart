import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lgu_one/timetable/class_alarms.dart';
import 'package:lgu_one/timetable/timetable_class.dart';

/// Shown while a class alarm rings, also over the lock screen.
class AlarmScreen extends StatefulWidget {
  final ClassAlarm alarm;

  /// Called once it is answered.
  final VoidCallback onDone;

  const AlarmScreen({super.key, required this.alarm, required this.onDone});

  @override
  State<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends State<AlarmScreen> {
  // The sound ends by itself then too.
  late final Timer _timeout = Timer(kAlarmRingTime, _finish);
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _timeout;
  }

  @override
  void dispose() {
    _timeout.cancel();
    super.dispose();
  }

  Future<void> _finish({bool snooze = false}) async {
    if (_done) return;
    _done = true;
    try {
      if (snooze) await ClassAlarms.snooze(widget.alarm);
      await ClassAlarms.stopRinging(widget.alarm);
    } catch (e) {
      debugPrint('Could not answer the alarm: $e');
    }
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    final alarm = widget.alarm;
    return PopScope(
      // Back would hide the screen while it still rings.
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF021E16),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Image.asset('assets/images/alarm_clock.png', height: 120),
                    const SizedBox(height: 32),
                    Text(
                      alarm.title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: white,
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      [
                        formatTimeOfDay(alarm.startMinutes),
                        if (alarm.room.isNotEmpty) alarm.room,
                      ].join('  ·  '),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 56),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: white,
                        foregroundColor: const Color(0xFF021E16),
                        minimumSize: const Size.fromHeight(60),
                      ),
                      onPressed: _finish,
                      child: const Text(
                        'Dismiss',
                        style: TextStyle(fontSize: 18),
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: white,
                        side: const BorderSide(color: Colors.white54),
                        minimumSize: const Size.fromHeight(60),
                      ),
                      onPressed: () => _finish(snooze: true),
                      child: const Text(
                        'Snooze $kSnoozeMinutes min',
                        style: TextStyle(fontSize: 18),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
