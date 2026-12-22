import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

import 'notification_service.dart';

class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.notificationId,
    required this.title,
    required this.date,
    this.hour,
    this.minute,
    this.message = '',
    this.offsetMinutes,
    this.notificationFailed = false,
    this.repeatYearly = false,
  });

  final String id;
  final int notificationId;
  final String title;
  final DateTime date;
  final int? hour;
  final int? minute;
  final String message;
  final int? offsetMinutes;
  final bool notificationFailed;
  final bool repeatYearly;

  bool occursOn(DateTime day) =>
      day.year >= date.year &&
      day.month == date.month &&
      day.day == date.day &&
      (repeatYearly || day.year == date.year);

  DateTime? get eventTime => hour == null || minute == null
      ? null
      : DateTime(date.year, date.month, date.day, hour!, minute!);
  DateTime? get notificationTime => offsetMinutes == null || eventTime == null
      ? null
      : eventTime!.subtract(Duration(minutes: offsetMinutes!));

  CalendarEvent withFailure(bool failed) => CalendarEvent(
        id: id,
        notificationId: notificationId,
        title: title,
        date: date,
        hour: hour,
        minute: minute,
        message: message,
        offsetMinutes: offsetMinutes,
        notificationFailed: failed,
        repeatYearly: repeatYearly,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'notificationId': notificationId,
        'title': title,
        'date': date.toIso8601String(),
        'hour': hour,
        'minute': minute,
        'message': message,
        'offsetMinutes': offsetMinutes,
        'notificationFailed': notificationFailed,
        'repeatYearly': repeatYearly,
      };

  Map<String, Object?> toBackupJson() => Map.of(toJson())
    ..remove('notificationId')
    ..remove('notificationFailed');

  factory CalendarEvent.fromJson(Map<String, dynamic> json) => CalendarEvent(
        id: json['id'] as String,
        notificationId: json['notificationId'] as int,
        title: json['title'] as String,
        date: DateTime.parse(json['date'] as String),
        hour: json['hour'] as int?,
        minute: json['minute'] as int?,
        message: json['message'] as String? ?? '',
        offsetMinutes: json['offsetMinutes'] as int?,
        notificationFailed: json['notificationFailed'] as bool? ?? false,
        repeatYearly: json['repeatYearly'] as bool? ?? false,
      );
}

abstract class CalendarNotificationScheduler {
  Future<void> cancel(int id);
  Future<void> schedule(CalendarEvent event);
}

class DeviceCalendarNotificationScheduler
    implements CalendarNotificationScheduler {
  @override
  Future<void> cancel(int id) =>
      NotificationService.instance.cancelCalendarEvent(id);

  @override
  Future<void> schedule(CalendarEvent event) =>
      NotificationService.instance.scheduleCalendarEvent(
        id: event.notificationId,
        title: event.title,
        body: event.message.trim().isEmpty ? event.title : event.message.trim(),
        when: event.notificationTime!,
      );
}

class CalendarEventService extends ChangeNotifier {
  CalendarEventService(this._box, this._scheduler);

  final Box<String> _box;
  final CalendarNotificationScheduler _scheduler;

  static Future<CalendarEventService> initialize() async =>
      CalendarEventService(
        await Hive.openBox<String>('calendar_events_v1'),
        DeviceCalendarNotificationScheduler(),
      );

  List<CalendarEvent> get events => _box.values
      .map((value) =>
          CalendarEvent.fromJson(jsonDecode(value) as Map<String, dynamic>))
      .toList();

  static List<Map<String, dynamic>>? validateBackup(Object? raw) {
    if (raw is! List) throw const FormatException('Invalid reminders');
    final result = <Map<String, dynamic>>[];
    final ids = <String>{};
    for (final item in raw) {
      if (item is! Map) throw const FormatException('Invalid reminder');
      final value = Map<String, dynamic>.from(item);
      final id = value['id'];
      final title = value['title'];
      final date = value['date'];
      final hour = value['hour'];
      final minute = value['minute'];
      final offset = value['offsetMinutes'];
      if (id is! String || id.isEmpty || !ids.add(id) ||
          title is! String || title.trim().isEmpty ||
          date is! String || DateTime.tryParse(date) == null ||
          (hour == null) != (minute == null) ||
          (hour != null && (hour is! int || hour < 0 || hour > 23)) ||
          (minute != null && (minute is! int || minute < 0 || minute > 59)) ||
          (offset != null && (offset is! int || offset < 0 || hour == null)) ||
          (value['message'] != null && (value['message'] is! String || (value['message'] as String).length > 200)) ||
          (value['repeatYearly'] != null && value['repeatYearly'] is! bool)) {
        throw const FormatException('Invalid reminder');
      }
      result.add(value);
    }
    return result;
  }

  Future<bool> restoreBackup(List<Map<String, dynamic>> records) async {
    final previous = events;
    final ids = {for (final event in previous) event.id: event.notificationId};
    final reserved = previous.map((event) => event.notificationId).toSet();
    var nextId = -1;
    final restored = <CalendarEvent>[];
    for (final record in records) {
      final id = record['id'] as String;
      var notificationId = ids[id];
      if (notificationId == null) {
        while (reserved.contains(nextId)) { nextId--; }
        notificationId = nextId--;
        reserved.add(notificationId);
      }
      restored.add(CalendarEvent.fromJson({
        ...record, 'notificationId': notificationId, 'notificationFailed': false,
      }));
    }
    var allScheduled = true;
    final failedCancellations = <int>{};
    for (final event in previous) {
      try { await _scheduler.cancel(event.notificationId); }
      catch (_) { failedCancellations.add(event.notificationId); allScheduled = false; }
    }
    await _box.clear();
    for (final event in restored) {
      var failed = failedCancellations.contains(event.notificationId);
      final when = event.notificationTime;
      if (when != null && !failed) {
        if (!when.isAfter(DateTime.now())) {
          failed = true;
        } else {
          try { await _scheduler.schedule(event); } catch (_) { failed = true; }
        }
      }
      if (failed || (event.repeatYearly && when != null)) allScheduled = false;
      await _box.put(event.id, jsonEncode(event.withFailure(failed).toJson()));
    }
    notifyListeners();
    return allScheduled;
  }

  CalendarEvent create({
    required String title,
    required DateTime date,
    int? hour,
    int? minute,
    String message = '',
    int? offsetMinutes,
    bool repeatYearly = false,
    CalendarEvent? previous,
  }) {
    final ids = events.map((event) => event.notificationId).toSet();
    var notificationId = -1;
    while (ids.contains(notificationId)) {
      notificationId--;
    }
    return CalendarEvent(
      id: previous?.id ?? const Uuid().v4(),
      notificationId: previous?.notificationId ?? notificationId,
      title: title.trim(),
      date: DateTime(date.year, date.month, date.day),
      hour: hour,
      minute: minute,
      message: message.trim(),
      offsetMinutes: offsetMinutes,
      repeatYearly: repeatYearly,
    );
  }

  Future<bool> save(CalendarEvent event) async {
    if (event.title.trim().isEmpty ||
        event.message.length > 200 ||
        (event.offsetMinutes != null &&
            (event.notificationTime == null || event.offsetMinutes! < 0))) {
      throw ArgumentError('Invalid event');
    }
    final when = event.notificationTime;
    if (when != null && !when.isAfter(DateTime.now())) {
      throw ArgumentError('Notification time must be in the future.');
    }
    await _box.put(event.id,
        jsonEncode(event.withFailure(event.offsetMinutes != null).toJson()));
    notifyListeners();
    try {
      await _scheduler.cancel(event.notificationId);
      if (when != null) await _scheduler.schedule(event);
      await _box.put(event.id, jsonEncode(event.withFailure(false).toJson()));
      notifyListeners();
      return true;
    } catch (_) {
      await _box.put(event.id, jsonEncode(event.withFailure(true).toJson()));
      notifyListeners();
      return false;
    }
  }

  Future<void> delete(CalendarEvent event) async {
    await _scheduler.cancel(event.notificationId);
    await _box.delete(event.id);
    notifyListeners();
  }
}
