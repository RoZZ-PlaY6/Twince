import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../services/calendar_event_service.dart';
import '../services/user_preferences_service.dart';
import '../theme/app_theme.dart';
import '../theme/twince_theme.dart';
import '../widgets/material_icon.dart';

class ReminderScreen extends StatefulWidget {
  const ReminderScreen({super.key});

  @override
  State<ReminderScreen> createState() => _ReminderScreenState();
}

class _ReminderScreenState extends State<ReminderScreen> {
  late DateTime _selectedDate;
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
    _month = DateTime(now.year, now.month);
  }

  Future<void> _edit([CalendarEvent? event]) async {
    final service = context.read<CalendarEventService>();
    final saved = await showModalBottomSheet<CalendarEvent>(
      context: context,
      isScrollControlled: true,
      backgroundColor: event == null ? Colors.transparent : null,
      builder: (_) =>
          _EventForm(service: service, date: _selectedDate, event: event),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _selectedDate = saved.date;
      _month = DateTime(saved.date.year, saved.date.month);
    });
  }

  Future<void> _delete(CalendarEvent event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete event?'),
        content: Text('Delete ${event.title}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<CalendarEventService>().delete(event);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Could not cancel the notification; the event was not deleted.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final events = context.watch<CalendarEventService>().events;
    final selected = events
        .where((event) => event.occursOn(_selectedDate))
        .toList()
      ..sort((first, second) =>
          (first.hour ?? -1) * 60 +
          (first.minute ?? 0) -
          ((second.hour ?? -1) * 60 + (second.minute ?? 0)));
    final firstWeekday = DateTime(_month.year, _month.month).weekday % 7;
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    return SafeArea(
      child: Stack(children: [
      ListView(
        padding: EdgeInsets.fromLTRB(
            18, 20, 18, 110 + MediaQuery.paddingOf(context).bottom),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: DecoratedBox(
            decoration:
                AppTheme.neonCard(context: context, accent: AppTheme.cyan),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  IconButton(
                      tooltip: 'Previous month',
                      onPressed: () => setState(() =>
                          _month = DateTime(_month.year, _month.month - 1)),
                      icon: const Icon(Icons.chevron_left)),
                  Expanded(
                      child: Text(DateFormat.yMMMM().format(_month),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.bold))),
                  IconButton(
                      tooltip: 'Next month',
                      onPressed: () => setState(() =>
                          _month = DateTime(_month.year, _month.month + 1)),
                      icon: const Icon(Icons.chevron_right)),
                ]),
                Row(children: [
                  for (final day in ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
                    Expanded(child: Center(child: Text(day)))
                ]),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: ((firstWeekday + days + 6) ~/ 7) * 7,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7, mainAxisExtent: 44),
                  itemBuilder: (context, index) {
                    final day = index - firstWeekday + 1;
                    if (day < 1 || day > days) return const SizedBox.shrink();
                    final date = DateTime(_month.year, _month.month, day);
                    final marked = events
                        .any((event) => event.occursOn(date));
                    return Semantics(
                      label:
                          '${DateFormat.yMMMd().format(date)}${marked ? ', has events' : ''}',
                      selected: DateUtils.isSameDay(date, _selectedDate),
                      button: true,
                      child: InkWell(
                        key: ValueKey(
                            'calendar-day-${DateFormat('yyyy-MM-dd').format(date)}'),
                        onTap: () => setState(() => _selectedDate = date),
                        borderRadius: BorderRadius.circular(30),
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color:
                                        DateUtils.isSameDay(date, _selectedDate)
                                            ? AppTheme.purple
                                            : Colors.transparent),
                                child: Center(child: Text('$day')),
                              ),
                              if (marked)
                                Container(
                                    key: ValueKey(
                                        'calendar-marker-${DateFormat('yyyy-MM-dd').format(date)}'),
                                    width: 5,
                                    height: 5,
                                    decoration: const BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: AppTheme.cyan)),
                            ]),
                      ),
                    );
                  },
                ),
              ]),
            ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(DateFormat.yMMMMd().format(_selectedDate),
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          if (selected.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child:
                    Text('No events on this day.', textAlign: TextAlign.center))
          else
            for (final event in selected)
              Card(
                  child: ListTile(
                title: Text(event.title),
                subtitle: Text(
                    '${event.eventTime == null ? 'No time' : DateFormat.Hm().format(event.eventTime!)}${event.notificationFailed ? ' · Notification not scheduled; edit to retry' : ''}'),
                onTap: () => _edit(event),
                trailing: IconButton(
                    tooltip: 'Delete event',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(event)),
              )),
        ],
      ),
      Positioned(
        right: 16,
        bottom: 16,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              colors: [AppTheme.cyan, AppTheme.blue, AppTheme.purple],
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.cyan.withValues(alpha: 0.35),
                blurRadius: 20,
                spreadRadius: 1,
              ),
              BoxShadow(
                color: AppTheme.purple.withValues(alpha: 0.3),
                blurRadius: 26,
                offset: const Offset(6, 4),
              ),
            ],
          ),
          child: FloatingActionButton.extended(
            elevation: 0,
            backgroundColor: Colors.transparent,
            onPressed: () => _edit(),
            icon: const MaterialIcon(Icons.add_rounded),
            label: const Text('Add Event',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ),
      ]),
    );
  }
}

class _EventForm extends StatefulWidget {
  const _EventForm({required this.service, required this.date, this.event});
  final CalendarEventService service;
  final DateTime date;
  final CalendarEvent? event;

  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _message;
  late final TextEditingController _amount;
  late DateTime _date;
  TimeOfDay? _time;
  bool _hasEventTime = false;
  bool _repeatYearly = false;
  late String _timing;
  int _unit = 1;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final event = widget.event;
    _repeatYearly = event?.repeatYearly ?? false;
    _title = TextEditingController(text: event?.title ?? '');
    _message = TextEditingController(text: event?.message ?? '');
    _amount = TextEditingController(
        text: event?.offsetMinutes != null && event!.offsetMinutes! > 0
            ? '${event.offsetMinutes}'
            : '15');
    _date = event?.date ?? widget.date;
    if (event?.hour != null && event?.minute != null) {
      _time = TimeOfDay(hour: event!.hour!, minute: event.minute!);
      _hasEventTime = true;
    }
    _timing = event?.offsetMinutes == null
        ? 'none'
        : event!.offsetMinutes == 0
            ? 'at'
            : 'custom';
    _amount.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    _amount.removeListener(_refresh);
    _amount.dispose();
    super.dispose();
  }

  int? get _offset => switch (_timing) {
        'at' => 0,
        'custom' => (int.tryParse(_amount.text) ?? 0) * _unit,
        _ => null,
      };

  DateTime? get _scheduled => _offset == null || _time == null
      ? null
      : DateTime(_date.year, _date.month, _date.day, _time!.hour, _time!.minute)
          .subtract(Duration(minutes: _offset!));

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_offset != null && _time == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Set an event time or select None.')));
      return;
    }
    if (_scheduled != null && !_scheduled!.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Notification time has passed. Adjust it or select None.')));
      return;
    }
    setState(() => _saving = true);
    final event = widget.service.create(
        title: _title.text,
        date: _date,
        hour: _time?.hour,
        minute: _time?.minute,
        message: _message.text,
        offsetMinutes: _offset,
        repeatYearly: _repeatYearly,
        previous: widget.event);
    try {
      final scheduled = await widget.service.save(event);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, event);
      messenger.showSnackBar(SnackBar(
          content: Text(scheduled
                          ? (_repeatYearly && _offset != null
                              ? 'Event saved. Only the first notification is scheduled; later yearly notifications are not supported.'
                              : 'Event saved.')
                          : 'Event saved, but the notification was not scheduled or updated. A previous notification may still be active; edit to retry.')));
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not save the event.')));
      }
    }
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
      builder: (context, child) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            colorScheme: theme.colorScheme.copyWith(
              primary: AppTheme.purple,
              onPrimary: Colors.white,
              surface: const Color(0xFF171638),
              onSurface: Colors.white,
            ),
            timePickerTheme: TimePickerThemeData(
              backgroundColor: const Color(0xFF171638),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              hourMinuteTextStyle: const TextStyle(
                  fontSize: 32, fontWeight: FontWeight.w600, height: 1),
              hourMinuteShape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              dialHandColor: AppTheme.purple,
              dialBackgroundColor: const Color(0xFF26214B),
              entryModeIconColor: AppTheme.purple,
              inputDecorationTheme: InputDecorationTheme(
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          child: child!,
        );
      },
    );
    if (time != null && mounted) setState(() => _time = time);
  }

  bool get _midnight =>
      UserPreferencesService.instance.appTheme == TwinceThemeId.midnight;

  Color get _createInputColor =>
      _midnight ? const Color(0xFF121F3B) : const Color(0xFF281D4D);
  Color get _createMuted =>
      _midnight ? const Color(0xFF9EAAC0) : const Color(0xFFB4AEC9);
  Color get _createText =>
      _midnight ? const Color(0xFFF3F5FF) : const Color(0xFFF4F3FF);

  InputDecoration _createInput(String hint, {IconData? icon}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: _midnight ? const Color(0xFF2E568F) : const Color(0xFF354D8C)),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: _createMuted),
      prefixIcon: icon == null ? null : Icon(icon, color: AppTheme.purple),
      filled: true,
      fillColor: _createInputColor,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: _midnight ? const Color(0xFF5C9BEA) : const Color(0xFFA78BFA), width: 1.5),
      ),
    );
  }

  BoxDecoration _createCard({Color? color}) =>
      BoxDecoration(
        color: color ?? (_midnight ? const Color(0xFF121C39) : const Color(0xFF151D43)),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _midnight ? const Color(0xFF294D85) : const Color(0xFF354D8C)),
      );

  Widget _createPill({required IconData icon, required String label,
      required VoidCallback onTap}) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: _createCard(color: _createInputColor),
            child: Row(mainAxisAlignment: _midnight ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              Icon(icon, color: _midnight ? const Color(0xFFAFA5FF) : AppTheme.purple, size: 20),
              const SizedBox(width: 10),
              if (_midnight)
                Flexible(child: Text(label, textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFC6BCFF))))
              else
                Expanded(child: Text(label,
                    style: const TextStyle(color: Color(0xFFF4F3FF)))),
            ]),
          ),
        ),
      );

  Widget _buildCreateForm(BuildContext context) => Container(
        key: const ValueKey('add-event-panel'),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: _midnight ? const [Color(0xFF0C142B), Color(0xFF101A33)] : const [Color(0xFF120F32), Color(0xFF19163F)],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: _midnight ? const Color(0xFF294D85) : const Color(0xFF354D8C)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Form(
                    key: _form,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: _createCard(),
                          child: Row(children: [
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                gradient: const LinearGradient(colors: [
                                  Color(0xFF12B9E6), Color(0xFF7950F2),
                                ]),
                                boxShadow: [BoxShadow(
                                  color: AppTheme.purple.withValues(alpha: 0.25),
                                  blurRadius: 12,
                                )],
                              ),
                              child: const Icon(Icons.add, color: Colors.white),
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Add Event', style: TextStyle(
                                  color: _createText, fontSize: 23,
                                  fontWeight: FontWeight.bold)),
                                Text('Plan something to look forward to',
                                  style: TextStyle(color: _createMuted, fontSize: 14)),
                              ],
                            )),
                            IconButton.filled(
                              tooltip: 'Close',
                              style: IconButton.styleFrom(
                                backgroundColor: const Color(0xFF263155),
                                foregroundColor: const Color(0xFFF4F3FF),
                              ),
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(Icons.close),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _title,
                          style: TextStyle(color: _createText),
                          decoration: _createInput('Event title', icon: Icons.edit_outlined),
                          validator: (value) => value == null || value.trim().isEmpty
                              ? 'Enter a title.' : null,
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: _createCard(),
                          child: Column(children: [
                            _createPill(icon: Icons.calendar_today_outlined,
                              label: 'Date: ${DateFormat.yMMMd().format(_date)}',
                              onTap: _pickDate),
                            Material(
                              color: Colors.transparent,
                              child: SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              secondary: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.purple.withValues(alpha: 0.24),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(Icons.access_time_rounded,
                                  color: Color(0xFFA78BFA)),
                              ),
                              title: const Text('Event time', style: TextStyle(
                                color: Color(0xFFF4F3FF), fontWeight: FontWeight.w800)),
                              subtitle: Text('Optional', style: TextStyle(
                                color: _createMuted)),
                              value: _hasEventTime,
                              activeThumbColor: Colors.white,
                              activeTrackColor: AppTheme.cyan,
                              inactiveThumbColor: _midnight ? const Color(0xFFD0D9EC) : null,
                              inactiveTrackColor: _midnight ? const Color(0xFF1C2C4B) : null,
                              trackOutlineColor: _midnight ? WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? null : const Color(0xFF607596)) : null,
                              onChanged: (value) => setState(() {
                                _hasEventTime = value;
                                if (!value) _time = null;
                              }),
                              ),
                            ),
                            if (_hasEventTime)
                              _createPill(icon: Icons.access_time,
                                label: _time?.format(context) ?? 'Select time',
                                onTap: _pickTime),
                            Material(
                              color: Colors.transparent,
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                secondary: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppTheme.purple.withValues(alpha: 0.24),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(Icons.repeat_rounded,
                                      color: Color(0xFFA78BFA)),
                                ),
                                title: const Text('Fix', style: TextStyle(
                                  color: Color(0xFFF4F3FF), fontWeight: FontWeight.w800)),
                                subtitle: Text('Repeat every year', style: TextStyle(
                                  color: _createMuted)),
                                value: _repeatYearly,
                                activeThumbColor: Colors.white,
                                activeTrackColor: AppTheme.cyan,
                                inactiveThumbColor: _midnight ? const Color(0xFFD0D9EC) : null,
                                inactiveTrackColor: _midnight ? const Color(0xFF1C2C4B) : null,
                                trackOutlineColor: _midnight ? WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? null : const Color(0xFF607596)) : null,
                                onChanged: (value) => setState(() => _repeatYearly = value),
                              ),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _message,
                          maxLength: 200,
                          style: TextStyle(color: _createText),
                          decoration: _createInput('Custom notification message',
                            icon: Icons.message_outlined).copyWith(
                              counterStyle: TextStyle(color: _createMuted)),
                        ),
                        const SizedBox(height: 12),
                        const Text('Reminder timing', style: TextStyle(
                          color: Color(0xFFF4F3FF), fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: _timing,
                          isExpanded: true,
                          dropdownColor: _createInputColor,
                          style: TextStyle(color: _createText),
                          decoration: _createInput('Reminder timing'),
                          items: const [
                            DropdownMenuItem(value: 'none', child: Text('None')),
                            DropdownMenuItem(value: 'at', child: Text('At event time')),
                            DropdownMenuItem(value: 'custom', child: Text('Custom before event')),
                          ],
                          onChanged: (value) => setState(() => _timing = value!),
                        ),
                        if (_timing == 'custom') ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _amount,
                            keyboardType: TextInputType.number,
                            style: TextStyle(color: _createText),
                            decoration: _createInput('Before event').copyWith(labelText: 'Before event'),
                            validator: (value) => int.tryParse(value ?? '') == null ||
                                    int.parse(value!) <= 0 ? 'Enter a positive number.' : null,
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<int>(
                            initialValue: _unit,
                            isExpanded: true,
                            dropdownColor: _createInputColor,
                            style: TextStyle(color: _createText),
                            decoration: _createInput('Unit'),
                            items: const [
                              DropdownMenuItem(value: 1, child: Text('Minutes')),
                              DropdownMenuItem(value: 60, child: Text('Hours')),
                              DropdownMenuItem(value: 1440, child: Text('Days')),
                            ],
                            onChanged: (value) => setState(() => _unit = value!),
                          ),
                        ],
                        if (_timing != 'none')
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(_scheduled == null
                              ? 'Set an event time to schedule a notification.'
                              : 'Notification: ${DateFormat.yMMMd().add_Hm().format(_scheduled!)}${_scheduled!.isAfter(DateTime.now()) ? '' : ' (has passed)'}\nDelivery time may vary by device.',
                              style: TextStyle(color: _createMuted)),
                          ),
                        if (_repeatYearly && _timing != 'none')
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text('Only the first notification is scheduled; later yearly notifications are not supported.',
                              style: TextStyle(color: Color(0xFFB4AEC9))),
                          ),
                        const SizedBox(height: 14),
                        Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [Color(0xFF237CFF), Color(0xFF7950F2)]),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: _saving ? null : _save,
                            child: const Text('Save event', style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => widget.event == null
      ? _buildCreateForm(context)
      : Padding(
        padding: EdgeInsets.fromLTRB(
            20, 16, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: SafeArea(
            child: Form(
          key: _form,
          child: SingleChildScrollView(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Text(widget.event == null ? 'Add Event' : 'Edit event',
                    style: Theme.of(context).textTheme.titleLarge),
                TextFormField(
                    controller: _title,
                    decoration: const InputDecoration(labelText: 'Title'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a title.'
                        : null),
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Date'),
                    subtitle: Text(DateFormat.yMMMd().format(_date)),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: _pickDate),
                SwitchTheme(
                  data: SwitchTheme.of(context).copyWith(
                    thumbColor: const WidgetStatePropertyAll(Colors.white),
                    trackColor: WidgetStateProperty.resolveWith((states) =>
                        states.contains(WidgetState.selected)
                            ? AppTheme.cyan
                            : const Color(0xFF26375E)),
                  ),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppTheme.purple.withValues(alpha: 0.35),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.purple.withValues(alpha: 0.45),
                            blurRadius: 14,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.access_time_rounded),
                    ),
                    title: const Text('Event time',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    value: _hasEventTime,
                    onChanged: (value) => setState(() {
                      _hasEventTime = value;
                      if (!value) _time = null;
                    }),
                  ),
                ),
                if (_hasEventTime) ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Select time'),
                    subtitle: Text(_time?.format(context) ?? 'No time selected'),
                    trailing: const Icon(Icons.access_time),
                    onTap: _pickTime),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.repeat_rounded, color: AppTheme.purple),
                  title: const Text('Fix', style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text('Repeat every year'),
                  value: _repeatYearly,
                  onChanged: (value) => setState(() => _repeatYearly = value),
                ),
                TextFormField(
                    controller: _message,
                    maxLength: 200,
                    decoration: const InputDecoration(
                        labelText: 'Custom notification message')),
                DropdownButtonFormField<String>(
                    initialValue: _timing,
                    decoration:
                        const InputDecoration(labelText: 'Reminder timing'),
                    items: const [
                      DropdownMenuItem(value: 'none', child: Text('None')),
                      DropdownMenuItem(
                          value: 'at', child: Text('At event time')),
                      DropdownMenuItem(
                          value: 'custom', child: Text('Custom before event')),
                    ],
                    onChanged: (value) => setState(() => _timing = value!)),
                if (_timing == 'custom')
                  Row(children: [
                    Expanded(
                        child: TextFormField(
                            controller: _amount,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Before event'),
                            validator: (value) =>
                                int.tryParse(value ?? '') == null ||
                                        int.parse(value!) <= 0
                                    ? 'Enter a positive number.'
                                    : null)),
                    const SizedBox(width: 12),
                    DropdownButton<int>(
                        value: _unit,
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('Minutes')),
                          DropdownMenuItem(value: 60, child: Text('Hours')),
                          DropdownMenuItem(value: 1440, child: Text('Days'))
                        ],
                        onChanged: (value) => setState(() => _unit = value!)),
                  ]),
                if (_timing != 'none')
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(_scheduled == null
                          ? 'Set an event time to schedule a notification.'
                          : 'Notification: ${DateFormat.yMMMd().add_Hm().format(_scheduled!)}${_scheduled!.isAfter(DateTime.now()) ? '' : ' (has passed)'}\nDelivery time may vary by device.')),
                if (_repeatYearly && _timing != 'none')
                  const Text('Only the first notification is scheduled; later yearly notifications are not supported.'),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: _saving ? null : _save,
                    child: const Text('Save event')),
              ])),
        )),
      );
}
