import 'package:app_settings/app_settings.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/auth/student_auth_service.dart';
import 'package:lgu_one/notification/notification_service.dart';
import 'package:lgu_one/timetable/class_alarms.dart';
import 'package:lgu_one/timetable/edit_class_sheet.dart';
import 'package:lgu_one/timetable/subject_history.dart';
import 'package:lgu_one/timetable/timetable_class.dart';
import 'package:lgu_one/timetable/timetable_service.dart';
import 'package:lgu_one/utils/flushbar.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:lgu_one/utils/web_layout.dart';
import 'package:permission_handler/permission_handler.dart';

/// The student's weekly classes, one tab per day, with reminders sent as
/// push notifications.
class TimetableScreen extends StatelessWidget {
  const TimetableScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, _) {
        final student = StudentAuthService.instance.currentStudent;
        if (student == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Timetable Reminders')),
            body: const Center(child: Text('Sign in to see your timetable.')),
          );
        }
        // Keyed by uid so a different account starts a fresh stream.
        return _Timetable(key: ValueKey(student.uid), uid: student.uid);
      },
    );
  }
}

class _Timetable extends StatefulWidget {
  final String uid;
  const _Timetable({super.key, required this.uid});

  @override
  State<_Timetable> createState() => _TimetableState();
}

class _TimetableState extends State<_Timetable>
    with SingleTickerProviderStateMixin {
  late Stream<List<TimetableClass>> _stream = TimetableService.classes(
    widget.uid,
  );
  late final _tabs = TabController(
    length: 7,
    vsync: this,
    initialIndex: weekdayInPakistan() - 1,
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _fail(String message) =>
      showFlushbar(context, message, color: Colors.red.shade900);

  Future<void> _edit(
    List<TimetableClass> classes, [
    TimetableClass? existing,
  ]) async {
    final subjects = await SubjectHistory.load(widget.uid, classes);
    if (!mounted) return;
    var synced = true;
    final saved = await EditClassSheet(
      existing: existing,
      weekday: _tabs.index + 1,
      classes: classes,
      subjects: subjects,
      onRemoveSubject: (s) => SubjectHistory.remove(widget.uid, s),
      onSave: (c) async {
        synced = await TimetableService.save(widget.uid, c);
        // Changing only a class's time shouldn't bring back a suggestion the
        // student removed.
        if (c.subject != existing?.subject) {
          await SubjectHistory.add(widget.uid, c.subject);
        }
      },
    ).show(context);
    if (saved == null || !mounted) return;
    _tabs.animateTo(saved.weekday - 1);
    await showFlushbar(
      context,
      synced
          ? 'Class saved.'
          : 'Class saved on this phone. Reminders start once you are online.',
    );
  }

  Future<void> _setEnabled(TimetableClass c, bool enabled) async {
    try {
      await TimetableService.save(widget.uid, c.withEnabled(enabled));
    } catch (_) {
      if (mounted) await _fail('Could not change the reminders. Try again.');
    }
  }

  Future<void> _delete(TimetableClass c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this class?'),
        content: Text(
          '${c.title} on ${kWeekdayNames[c.weekday - 1]} and its reminders '
          'will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await TimetableService.delete(c.id);
    } catch (_) {
      if (mounted) await _fail('Could not delete the class. Try again.');
    }
  }

  Widget _day(int weekday, AsyncSnapshot<List<TimetableClass>> snapshot) {
    final Widget body;
    if (snapshot.hasError) {
      body = const RefreshableCenter(
        child: _Message(
          icon: Icons.cloud_off,
          title: 'Your timetable could not be loaded',
          text: 'Check your connection and pull down to try again.',
        ),
      );
    } else if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    } else {
      final all = snapshot.data!;
      final classes = all.where((c) => c.weekday == weekday).toList();
      body = classes.isEmpty
          ? RefreshableCenter(
              child: _Message(
                icon: Icons.event_available,
                title: 'No classes on ${kWeekdayNames[weekday - 1]}',
                text: 'Add a class to get a reminder before it starts.',
              ),
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              // Leaves room for the button below the last class.
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              itemCount: classes.length,
              itemBuilder: (_, i) => TimetableClassCard(
                item: classes[i],
                clashes: classes.any(
                  (c) => c.id != classes[i].id && c.overlaps(classes[i]),
                ),
                onEdit: () => _edit(all, classes[i]),
                onDelete: () => _delete(classes[i]),
                onEnabled: (v) => _setEnabled(classes[i], v),
              ),
            );
    }
    return PullToRefresh(
      fetch: () => fetchFresh(TimetableService.query(widget.uid)),
      onRefreshed: () =>
          setState(() => _stream = TimetableService.classes(widget.uid)),
      child: body,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<TimetableClass>>(
      stream: _stream,
      builder: (context, snapshot) {
        return Scaffold(
          // Only the class sheet uses the keyboard, and it moves itself.
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            title: const Text('Timetable Reminders'),
            bottom: TabBar(
              controller: _tabs,
              labelPadding: EdgeInsets.zero,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              indicatorColor: Colors.white,
              tabs: [
                for (final name in kWeekdayNames)
                  Tab(text: name.substring(0, 3)),
              ],
            ),
          ),
          floatingActionButton: snapshot.hasData
              ? FloatingActionButton.extended(
                  onPressed: () => _edit(snapshot.data!),
                  icon: const Icon(Icons.add),
                  label: const Text('Add class'),
                )
              : null,
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isWideWeb(context) ? 760 : double.infinity,
              ),
              child: Column(
                children: [
                  _DeliveryNotice(
                    hasAlarms:
                        snapshot.data?.any((c) => c.enabled && c.alarm) ??
                        false,
                  ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabs,
                      children: [
                        for (var day = 1; day <= 7; day++) _day(day, snapshot),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One class in a day's list.
class TimetableClassCard extends StatelessWidget {
  final TimetableClass item;

  /// Another class is on at the same time.
  final bool clashes;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onEnabled;

  const TimetableClassCard({
    super.key,
    required this.item,
    required this.clashes,
    required this.onEdit,
    required this.onDelete,
    required this.onEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);
    final place = [
      item.room,
      item.teacher,
    ].where((s) => s.isNotEmpty).join(' · ');

    Widget line(IconData icon, String text, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color ?? muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: color ?? muted),
            ),
          ),
        ],
      ),
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.timeLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (place.isNotEmpty) line(Icons.place_outlined, place),
                    line(
                      !item.enabled
                          ? Icons.notifications_off_outlined
                          : item.alarm
                          ? Icons.alarm
                          : Icons.notifications_outlined,
                      item.reminderLabel,
                    ),
                    if (clashes)
                      line(
                        Icons.warning_amber_rounded,
                        'Overlaps another class',
                        color: theme.brightness == Brightness.dark
                            ? Colors.orange.shade300
                            : Colors.orange.shade900,
                      ),
                  ],
                ),
              ),
              Tooltip(
                message: 'Reminders for ${item.title}',
                child: Switch(value: item.enabled, onChanged: onEnabled),
              ),
              PopupMenuButton<String>(
                tooltip: 'Class actions',
                onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _Message({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 56,
            color: theme.colorScheme.primary.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Says when reminders can't reach this device: on the web they arrive on the
/// student's phone, and on a phone notifications or alarms may not be allowed.
class _DeliveryNotice extends StatefulWidget {
  final bool hasAlarms;
  const _DeliveryNotice({required this.hasAlarms});

  @override
  State<_DeliveryNotice> createState() => _DeliveryNoticeState();
}

class _DeliveryNoticeState extends State<_DeliveryNotice>
    with WidgetsBindingObserver {
  static bool get _isPhone =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool _off = false;
  AlarmPermission? _missing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(_DeliveryNotice old) {
    super.didUpdateWidget(old);
    if (widget.hasAlarms != old.hasAlarms) _check();
  }

  // Back from the system settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _check();
      ClassAlarms.refresh();
    }
  }

  Future<void> _check() async {
    if (!_isPhone) return;
    final granted = await Permission.notification.isGranted;
    final missing = widget.hasAlarms
        ? await ClassAlarms.missingPermission()
        : null;
    if (!mounted) return;
    setState(() {
      _off = !granted;
      _missing = missing;
    });
  }

  Future<void> _enable() async {
    if (!_off && _missing != null) {
      await ClassAlarms.request(_missing!);
      await _check();
      return;
    }
    // When Android no longer shows its dialog the request returns at once, so
    // send the student to the settings instead (as the home screen does).
    final stopwatch = Stopwatch()..start();
    final granted = await NotificationService().requestNotificationPermission();
    if (!granted && stopwatch.elapsedMilliseconds < 400) {
      await AppSettings.openAppSettings(type: AppSettingsType.notification);
    }
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    if (_isPhone && !_off && _missing == null) return const SizedBox.shrink();
    final message = !_isPhone
        ? 'Reminders arrive on the LGU Connect Android app when you are '
              'signed in there with the same account.'
        : _off
        ? 'Notifications are off, so class reminders can\'t reach you.'
        : _missing == AlarmPermission.exact
        ? 'Allow "Alarms & reminders" so your class alarms ring on time.'
        : 'Allow full-screen notifications so class alarms show over the '
              'lock screen.';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = isDark
        ? const Color(0xFFFFF3CD)
        : const Color(0xFF5D4300);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF5D4B12) : const Color(0xFFFFF3CD),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: foreground.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            _isPhone ? Icons.notifications_off_outlined : Icons.phone_android,
            size: 18,
            color: foreground,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                message,
                style: TextStyle(fontSize: 13, color: foreground),
              ),
            ),
          ),
          if (_isPhone)
            TextButton(
              onPressed: _enable,
              style: TextButton.styleFrom(foregroundColor: foreground),
              child: Text(_off ? 'Enable' : 'Allow'),
            ),
        ],
      ),
    );
  }
}
