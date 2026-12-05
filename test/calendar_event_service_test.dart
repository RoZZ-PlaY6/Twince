import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:provider/provider.dart';
import 'package:twince/screens/reminder_screen.dart';
import 'package:twince/services/calendar_event_service.dart';
import 'package:twince/services/export_service.dart';
import 'package:twince/services/import_service.dart';
import 'package:twince/services/storage_service.dart';
import 'package:twince/models/task.dart';
import 'package:twince/models/recurring_task.dart';

class _TaskStore extends ChangeNotifier implements StorageService {
  @override
  List<Task> getAllTasks() => [];
  @override
  List<RecurringTask> getRecurringTasks() => [];
  @override
  Future<void> clearAllData() async {}
  @override
  Future<void> generateRecurringInstances({DateTime? now}) async {}
  @override
  Future<void> reconcile() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Scheduler implements CalendarNotificationScheduler {
  final pending = <int, CalendarEvent>{};
  bool fail = false;

  @override
  Future<void> cancel(int id) async => pending.remove(id);

  @override
  Future<void> schedule(CalendarEvent event) async {
    if (fail) throw StateError('Permission denied');
    pending[event.notificationId] = event;
  }
}

class _WidgetService extends CalendarEventService {
  _WidgetService(Box<String> box, this.scheduler) : super(box, scheduler);

  final _Scheduler scheduler;
  final List<CalendarEvent> stored = [];

  @override
  List<CalendarEvent> get events => List.of(stored);

  @override
  Future<bool> save(CalendarEvent event) async {
    stored.removeWhere((existing) => existing.id == event.id);
    stored.add(event);
    await scheduler.cancel(event.notificationId);
    if (event.notificationTime != null) await scheduler.schedule(event);
    notifyListeners();
    return true;
  }

  @override
  Future<void> delete(CalendarEvent event) async {
    await scheduler.cancel(event.notificationId);
    stored.removeWhere((existing) => existing.id == event.id);
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late Box<String> box;
  late _Scheduler scheduler;
  late CalendarEventService service;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('twince_events');
    Hive.init(directory.path);
    box = await Hive.openBox<String>('events_test');
    scheduler = _Scheduler();
    service = CalendarEventService(box, scheduler);
  });

  tearDown(() async {
    service.dispose();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('saves, restores, reschedules and deletes a 15-minute reminder',
      () async {
    final date = DateTime.now().add(const Duration(days: 3));
    final event = service.create(
        title: 'Dentist',
        date: date,
        hour: 9,
        minute: 0,
        message: 'Custom message',
        offsetMinutes: 15);
    expect(event.notificationTime,
        DateTime(date.year, date.month, date.day, 8, 45));
    expect(await service.save(event), isTrue);
    expect(scheduler.pending[event.notificationId]?.message, 'Custom message');
    await box.close();
    box = await Hive.openBox<String>('events_test');
    service.dispose();
    service = CalendarEventService(box, scheduler);
    final restored = service.events.single;
    expect(restored.id, event.id);
    final edited = service.create(
        title: 'Changed',
        date: date,
        hour: 10,
        minute: 0,
        offsetMinutes: 15,
        previous: restored);
    expect(await service.save(edited), isTrue);
    expect(scheduler.pending.length, 1);
    expect(scheduler.pending.values.single.notificationTime,
        DateTime(date.year, date.month, date.day, 9, 45));
    await service.delete(edited);
    expect(scheduler.pending, isEmpty);
    expect(service.events, isEmpty);
  });

  test('midnight offsets, date-only events and denied scheduling', () async {
    final date = DateTime.now().add(const Duration(days: 3));
    final event = service.create(
        title: 'Night', date: date, hour: 0, minute: 5, offsetMinutes: 15);
    final scheduled = event.notificationTime!;
    expect(
        scheduled,
        DateTime(date.year, date.month, date.day)
            .subtract(const Duration(minutes: 10)));
    scheduler.fail = true;
    expect(await service.save(event), isFalse);
    expect(service.events.single.notificationFailed, isTrue);
    final noReminder =
        service.create(title: 'Date only', date: date, previous: event);
    expect(await service.save(noReminder), isTrue);
    expect(scheduler.pending, isEmpty);
    expect(service.events.single.notificationTime, isNull);
    expect(service.events.single.notificationFailed, isFalse);
  });

  test('annual dates persist, skip non-leap years, and can be disabled', () async {
    final event = service.create(
      title: 'Birthday', date: DateTime(2024, 12, 5), repeatYearly: true);
    expect(await service.save(event), isTrue);
    await box.close();
    box = await Hive.openBox<String>('events_test');
    service.dispose();
    service = CalendarEventService(box, scheduler);
    final restored = service.events.single;
    expect(restored.repeatYearly, isTrue);
    expect(restored.eventTime, isNull);
    expect(restored.occursOn(DateTime(2025, 12, 5)), isTrue);
    expect(restored.occursOn(DateTime(2023, 12, 5)), isFalse);
    final leap = service.create(
      title: 'Leap', date: DateTime(2024, 2, 29), repeatYearly: true);
    expect(leap.occursOn(DateTime(2025, 2, 28)), isFalse);
    expect(leap.occursOn(DateTime(2028, 2, 29)), isTrue);
    final oneOff = service.create(
      title: restored.title, date: restored.date, previous: restored);
    expect(await service.save(oneOff), isTrue);
    expect(service.events.single.occursOn(DateTime(2025, 12, 5)), isFalse);
    expect(scheduler.pending, isEmpty);
    final oldJson = event.toJson()..remove('repeatYearly');
    expect(CalendarEvent.fromJson(oldJson).repeatYearly, isFalse);
  });

  test('annual notification edits replace and delete the pending schedule', () async {
    final date = DateTime.now().add(const Duration(days: 5));
    final recurring = service.create(title: 'Birthday', date: date,
        hour: 9, minute: 0, offsetMinutes: 15, repeatYearly: true);
    expect(await service.save(recurring), isTrue);
    expect(scheduler.pending.values.single.repeatYearly, isTrue);
    final changed = service.create(title: 'Updated', date: date,
        hour: 10, minute: 0, offsetMinutes: 15, previous: recurring);
    expect(await service.save(changed), isTrue);
    expect(scheduler.pending.length, 1);
    expect(scheduler.pending.values.single.repeatYearly, isFalse);
    await service.delete(changed);
    expect(scheduler.pending, isEmpty);
  });

  test('backup exports and restores reminder series and date-only events', () async {
    final tasks = _TaskStore();
    addTearDown(tasks.dispose);
    final firstDate = DateTime(DateTime.now().year + 1, 12, 5);
    final annual = service.create(title: 'Birthday', date: firstDate,
        hour: 9, minute: 0, message: 'Bring cake', offsetMinutes: 90,
        repeatYearly: true);
    await service.save(annual);
    final dateOnly = service.create(title: 'Date only', date: firstDate);
    await service.save(dateOnly);
    final backup = ExportService.instance.encodeBackup(tasks, calendarEvents: service)!;
    final payload = jsonDecode(backup) as Map<String, dynamic>;
    expect(payload['reminderEvents'], hasLength(2));
    expect((payload['reminderEvents'] as List).first, isNot(contains('notificationId')));
    final targetBox = await Hive.openBox<String>('restored_events');
    final targetScheduler = _Scheduler();
    var target = CalendarEventService(targetBox, targetScheduler);
    final imported = await ImportService.instance.importFromJson(tasks, backup, calendarEvents: target);
    expect(imported.status, ImportStatus.success);
    expect(imported.reminderNotificationWarning, isTrue);
    expect(targetScheduler.pending.length, 1);
    await targetBox.close();
    final reopened = await Hive.openBox<String>('restored_events');
    target.dispose();
    target = CalendarEventService(reopened, targetScheduler);
    final restored = target.events.firstWhere((event) => event.id == annual.id);
    expect(restored.title, 'Birthday');
    expect(restored.date, firstDate);
    expect(restored.hour, 9);
    expect(restored.minute, 0);
    expect(restored.message, 'Bring cake');
    expect(restored.offsetMinutes, 90);
    expect(restored.repeatYearly, isTrue);
    expect(restored.occursOn(DateTime(firstDate.year + 1, 12, 5)), isTrue);
    expect(target.events.firstWhere((event) => event.id == dateOnly.id).eventTime, isNull);
    expect((await ImportService.instance.importFromJson(tasks, backup, calendarEvents: target)).status, ImportStatus.success);
    expect(target.events, hasLength(2));
    expect(targetScheduler.pending, hasLength(1));
    final oldBackup = {
      'schemaVersion': 1,
      'hiveRecords': [{'box': 'legacy', 'type': 'Legacy', 'key': 'x', 'value': <String, Object>{}}],
    };
    expect((await ImportService.instance.importFromJson(tasks, jsonEncode(oldBackup), calendarEvents: target)).status, ImportStatus.success);
    expect(target.events, hasLength(2));
    payload['reminderEvents'] = [{'id': 'broken'}];
    expect((await ImportService.instance.importFromJson(tasks, jsonEncode(payload), calendarEvents: target)).status, ImportStatus.invalidFormat);
    expect(target.events, hasLength(2));
    target.dispose();
  });

  testWidgets('event form saves a 15-minute reminder and editing replaces it',
      (tester) async {
    service.dispose();
    service = _WidgetService(box, scheduler);
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
      value: service,
      child: const MaterialApp(home: Scaffold(body: ReminderScreen())),
    ));
    final tomorrow = DateTime.now().add(const Duration(days: 2));
    if (tomorrow.month != DateTime.now().month) {
      await tester.tap(find.byTooltip('Next month'));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final key =
        '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
    await tester.tap(find.byKey(ValueKey('calendar-day-$key')));
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Add Event'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Event title'), 'Dentist');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Custom notification message'),
        'Bring card');
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Event time')).value,
        isFalse);
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Fix')).value,
        isFalse);
    await tester.tap(find.text('Fix'));
    await tester.pumpAndSettle();
    expect(find.text('Select time'), findsNothing);
    await tester.tap(find.text('Event time'));
    await tester.pumpAndSettle();
    expect(find.text('Select time'), findsOneWidget);
    await tester.tap(find.text('Select time'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final hourFields = find.byType(TextField);
    await tester.enterText(
        hourFields.at(hourFields.evaluate().length - 2), '09');
    await tester.enterText(hourFields.last, '00');
    if (find.text('AM').evaluate().isNotEmpty) {
      await tester.tap(find.text('AM').last);
    }
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom before event').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('08:45'), findsOneWidget);
    await tester.ensureVisible(find.text('Save event'));
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();
    expect(service.events.single.title, 'Dentist');
    expect(scheduler.pending.values.single.message, 'Bring card');
    expect(service.events.single.repeatYearly, isTrue);
    expect(scheduler.pending.values.single.notificationTime!.hour, 8);
    expect(find.byKey(ValueKey('calendar-marker-$key')), findsOneWidget);
    final eventTitle = find.descendant(
        of: find.byType(ListTile), matching: find.text('Dentist'));
    await tester.ensureVisible(eventTitle);
    await tester.tap(eventTitle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Event time')).value,
        isTrue);
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Fix')).value,
        isTrue);
    await tester.tap(find.text('Fix'));
    await tester.pumpAndSettle();
    expect(find.text('Select time'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Title'), 'Updated dentist');
    await tester.ensureVisible(find.text('Save event'));
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();
    expect(scheduler.pending.length, 1);
    expect(scheduler.pending.values.single.title, 'Updated dentist');
    expect(service.events.single.repeatYearly, isFalse);
    await tester.tap(find.text('Updated dentist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Event time'));
    await tester.pumpAndSettle();
    expect(find.text('Select time'), findsNothing);
    await tester.tap(find.text('Custom before event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save event'));
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();
    expect(service.events.single.eventTime, isNull);
    expect(scheduler.pending, isEmpty);
    await tester.ensureVisible(find.byTooltip('Delete event'));
    await tester.tap(find.byTooltip('Delete event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(scheduler.pending, isEmpty);
    expect(service.events, isEmpty);
  });
}
