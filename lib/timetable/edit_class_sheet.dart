import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lgu_one/timetable/timetable_class.dart';

/// The bottom sheet to add or change a class. Pops with the class once it is
/// saved; open it with [show].
class EditClassSheet extends StatefulWidget {
  /// The class to change, or null to add one.
  final TimetableClass? existing;

  /// Day picked at first when adding.
  final int weekday;

  /// The student's classes, to warn about overlaps.
  final List<TimetableClass> classes;

  /// Suggested while typing the subject.
  final List<String> subjects;

  /// Stops suggesting a subject.
  final void Function(String subject)? onRemoveSubject;

  /// Stores the class; throws when it can't.
  final Future<void> Function(TimetableClass) onSave;

  const EditClassSheet({
    super.key,
    this.existing,
    this.weekday = DateTime.monday,
    required this.classes,
    this.subjects = const [],
    this.onRemoveSubject,
    required this.onSave,
  });

  Future<TimetableClass?> show(BuildContext context) =>
      showModalBottomSheet<TimetableClass>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        // A tall sheet looks rushed at the default 250 ms.
        sheetAnimationStyle: const AnimationStyle(
          duration: Duration(milliseconds: 400),
          reverseDuration: Duration(milliseconds: 250),
        ),
        builder: (_) => _AboveKeyboard(child: this),
      );

  @override
  State<EditClassSheet> createState() => _EditClassSheetState();
}

class _EditClassSheetState extends State<EditClassSheet> {
  static const _presets = [0, 5, 10, 15, 30, 60];

  final _timesKey = GlobalKey();
  late final _subject = TextEditingController(text: widget.existing?.subject);
  final _subjectFocus = FocusNode();
  late final _subjects = [...widget.subjects];
  late final _room = TextEditingController(text: widget.existing?.room);
  late final _teacher = TextEditingController(text: widget.existing?.teacher);
  late int _weekday = widget.existing?.weekday ?? widget.weekday;
  late int? _start = widget.existing?.startMinutes;
  late int? _end = widget.existing?.endMinutes;
  late final Set<int> _offsets = {
    ...widget.existing?.offsets ?? kDefaultReminders,
  };
  late bool _enabled = widget.existing?.enabled ?? true;
  late bool _alarm = widget.existing?.alarm ?? false;

  bool _submitted = false;
  bool _limitReached = false;
  bool _saveFailed = false;
  bool _saving = false;

  @override
  void dispose() {
    _subject.dispose();
    _subjectFocus.dispose();
    _room.dispose();
    _teacher.dispose();
    super.dispose();
  }

  String? get _startError =>
      _submitted && _start == null ? 'Choose a start time.' : null;

  String? get _endError => _start != null && _end != null && _end! <= _start!
      ? 'Must be after the start time.'
      : null;

  String? get _offsetsError {
    if (_limitReached) {
      return 'A class can have up to $kMaxReminders reminders. '
          'Remove one first.';
    }
    return _submitted && _enabled && _offsets.isEmpty
        ? 'Choose at least one, or turn reminders off.'
        : null;
  }

  Future<void> _pickTime({required bool start}) async {
    final initial =
        (start ? _start : _end ?? (_start == null ? null : _start! + 60)) ??
        8 * 60 + 30;
    final picked = await showTimePicker(
      context: context,
      helpText: start ? 'Class starts' : 'Class ends',
      initialTime: TimeOfDay(hour: initial ~/ 60 % 24, minute: initial % 60),
    );
    if (picked == null || !mounted) return;
    final minutes = picked.hour * 60 + picked.minute;
    setState(() => start ? _start = minutes : _end = minutes);
  }

  void _toggleOffset(int offset) => setState(() {
    _limitReached = false;
    if (_offsets.remove(offset)) return;
    if (_offsets.length >= kMaxReminders) {
      _limitReached = true;
    } else {
      _offsets.add(offset);
    }
  });

  Future<void> _addCustom() async {
    if (_offsets.length >= kMaxReminders) {
      setState(() => _limitReached = true);
      return;
    }
    final offset = await showDialog<int>(
      context: context,
      builder: (_) => _CustomReminderDialog(taken: _offsets),
    );
    if (offset != null && mounted) setState(() => _offsets.add(offset));
  }

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _limitReached = false;
      _saveFailed = false;
    });
    if (_startError != null || _endError != null) {
      // The times are near the top, out of sight from the save button.
      await Scrollable.ensureVisible(
        _timesKey.currentContext!,
        duration: const Duration(milliseconds: 250),
      );
      return;
    }
    if (_offsetsError != null) return;
    FocusScope.of(context).unfocus();

    final result = TimetableClass(
      id: widget.existing?.id ?? '',
      subject: _subject.text.trim(),
      room: _room.text.trim(),
      teacher: _teacher.text.trim(),
      weekday: _weekday,
      startMinutes: _start!,
      endMinutes: _end,
      offsets: _offsets.toList()..sort(),
      enabled: _enabled,
      alarm: _alarm,
    );
    final clashes = widget.classes
        .where((c) => c.id != result.id && c.overlaps(result))
        .toList();
    if (clashes.isNotEmpty && !await _confirmOverlap(clashes)) return;
    if (!mounted) return;

    setState(() => _saving = true);
    try {
      await widget.onSave(result);
      // Not when the sheet was closed while saving.
      if (mounted && (ModalRoute.of(context)?.isActive ?? false)) {
        Navigator.pop(context, result);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
    }
  }

  Future<bool> _confirmOverlap(List<TimetableClass> clashes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Classes overlap'),
        content: Text(
          'This is at the same time as '
          '${clashes.map((c) => '${c.title} (${c.timeLabel})').join(', ')}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Change time'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save anyway'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  InputDecoration _decoration(String label, {String? hint, String? error}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        errorText: error,
        errorMaxLines: 2,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  Iterable<String> _suggestions(TextEditingValue value) {
    final typed = value.text.trim().toLowerCase();
    return _subjects.where((s) {
      final subject = s.toLowerCase();
      return subject.contains(typed) && subject != typed;
    });
  }

  Widget _suggestionList(
    BuildContext context,
    AutocompleteOnSelected<String> onSelected,
    Iterable<String> options,
  ) => Align(
    alignment: AlignmentDirectional.topStart,
    child: StatefulBuilder(
      builder: (context, setListState) {
        final shown = options.where(_subjects.contains).toList();
        if (shown.isEmpty) return const SizedBox.shrink();
        return Material(
          elevation: 4,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: shown.length,
              itemBuilder: (_, i) => ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 16, right: 4),
                title: Text(shown[i]),
                onTap: () => onSelected(shown[i]),
                trailing: IconButton(
                  tooltip: 'Remove suggestion',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    setListState(() => _subjects.remove(shown[i]));
                    widget.onRemoveSubject?.call(shown[i]);
                  },
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _subjectField() => Autocomplete<String>(
    textEditingController: _subject,
    focusNode: _subjectFocus,
    optionsBuilder: _suggestions,
    onSelected: (_) => _subjectFocus.unfocus(),
    optionsViewBuilder: _suggestionList,
    // onFieldSubmitted isn't used: it would replace what the student typed
    // with the first suggestion.
    fieldViewBuilder: (_, controller, focusNode, _) => TextFormField(
      controller: controller,
      focusNode: focusNode,
      maxLength: 80,
      textCapitalization: TextCapitalization.words,
      decoration: _decoration(
        'Subject (optional)',
        hint: 'e.g. Data Structures',
      ),
    ),
  );

  Widget _timeField({required bool start}) {
    final value = start ? _start : _end;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _pickTime(start: start),
      child: InputDecorator(
        isEmpty: value == null,
        decoration:
            _decoration(
              start ? 'Starts' : 'Ends (optional)',
              error: start ? _startError : _endError,
            ).copyWith(
              suffixIcon: !start && value != null
                  ? IconButton(
                      tooltip: 'Clear end time',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _end = null),
                    )
                  : const Icon(Icons.schedule, size: 20),
            ),
        child: value == null ? null : Text(formatTimeOfDay(value)),
      ),
    );
  }

  Widget _reminders(ThemeData theme) {
    final custom = _offsets.where((o) => !_presets.contains(o)).toList()
      ..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _enabled,
          onChanged: (v) => setState(() => _enabled = v),
          title: const Text('Remind me'),
          subtitle: Text(
            _enabled
                ? 'How long before class? Choose up to $kMaxReminders.'
                : 'Off. Your chosen times are kept.',
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                icon: Icon(Icons.notifications_outlined),
                label: Text('Notification'),
              ),
              ButtonSegment(
                value: true,
                icon: Icon(Icons.alarm),
                label: Text('Alarm'),
              ),
            ],
            selected: {_alarm},
            onSelectionChanged: _enabled
                ? (s) => setState(() => _alarm = s.first)
                : null,
          ),
        ),
        if (_alarm)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              kIsWeb
                  ? 'Rings on your Android phone, once you open LGU Connect '
                        'there.'
                  : 'Rings like your phone\'s alarm until you dismiss it, '
                        'even on silent.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final offset in [..._presets, ...custom])
              FilterChip(
                label: Text(formatOffset(offset)),
                selected: _offsets.contains(offset),
                onSelected: _enabled ? (_) => _toggleOffset(offset) : null,
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Custom'),
              onPressed: _enabled ? _addCustom : null,
            ),
          ],
        ),
        if (_offsetsError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _offsetsError!,
              style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final highlight = isDark
        ? theme.colorScheme.secondary
        : const Color(0xFF4CAF50);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (context, scrollController) => Material(
        color: isDark ? const Color(0xFF021E16) : Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(
            color: highlight.withValues(alpha: isDark ? 0.2 : 0.35),
          ),
        ),
        child: SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          // Painted once, then only moved while the sheet slides.
          child: RepaintBoundary(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black26,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.existing == null ? 'Add class' : 'Edit class',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                const SizedBox(height: 16),
                _subjectField(),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: _weekday,
                  decoration: _decoration('Every'),
                  items: [
                    for (var day = 1; day <= 7; day++)
                      DropdownMenuItem(
                        value: day,
                        child: Text(kWeekdayNames[day - 1]),
                      ),
                  ],
                  onChanged: (v) => setState(() => _weekday = v ?? _weekday),
                ),
                const SizedBox(height: 16),
                Row(
                  key: _timesKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _timeField(start: true)),
                    const SizedBox(width: 12),
                    Expanded(child: _timeField(start: false)),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _room,
                  maxLength: 40,
                  decoration: _decoration(
                    'Room (optional)',
                    hint: 'e.g. Room 204',
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _teacher,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.words,
                  decoration: _decoration('Teacher (optional)'),
                ),
                _reminders(theme),
                const SizedBox(height: 24),
                if (_saveFailed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Could not save the class. Try again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ElevatedButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : const Text('Save class'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Moves the sheet up with the keyboard. On its own so the form isn't rebuilt
/// for every frame of the keyboard's animation.
class _AboveKeyboard extends StatelessWidget {
  final Widget child;
  const _AboveKeyboard({required this.child});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

/// Asks for a reminder time in minutes or hours. Pops with minutes.
class _CustomReminderDialog extends StatefulWidget {
  final Set<int> taken;
  const _CustomReminderDialog({required this.taken});

  @override
  State<_CustomReminderDialog> createState() => _CustomReminderDialogState();
}

class _CustomReminderDialogState extends State<_CustomReminderDialog> {
  final _value = TextEditingController();
  bool _hours = false;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _add() {
    final number = int.tryParse(_value.text) ?? 0;
    final offset = _hours ? number * 60 : number;
    final error = offset < 1
        ? 'Enter a number.'
        : offset > kMaxReminderOffset
        ? 'At most 24 hours before.'
        : widget.taken.contains(offset)
        ? 'You already have this reminder.'
        : null;
    if (error == null) {
      Navigator.pop(context, offset);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Custom reminder'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _value,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: InputDecoration(
              labelText: 'Time before class',
              errorText: _error,
            ),
            onSubmitted: (_) => _add(),
          ),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Minutes')),
              ButtonSegment(value: true, label: Text('Hours')),
            ],
            selected: {_hours},
            onSelectionChanged: (s) => setState(() => _hours = s.first),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
    );
  }
}
