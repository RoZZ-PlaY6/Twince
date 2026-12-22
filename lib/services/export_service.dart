import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/recurring_task.dart';
import '../models/task.dart';
import 'backup_library.dart';
import 'backup_policy.dart';
import 'backup_sections.dart';
import 'calendar_event_service.dart';
import 'plan_service.dart';
import 'storage_service.dart';
import 'weekly_task_service.dart';

enum ExportStatus { shared, noData, unavailable }

class ExportResult {
  const ExportResult(this.status);
  final ExportStatus status;
}

class ExportService {
  ExportService._();
  static final instance = ExportService._();
  static const _channel = MethodChannel('twince/export');

  // Encodes available app data as a JSON backup.
  String? encodeBackup(
    StorageService storage, {
    WeeklyTaskService? weeklyTasks,
    PlanService? plans,
    CalendarEventService? calendarEvents,
  }) {
    final tasks = storage.getAllTasks();
    final recurringDefinitions = storage.getRecurringTasks();
    final weekly = weeklyTasks?.getAll() ?? const <WeeklyTask>[];
    final weeklyCategories =
        weeklyTasks?.getCategories() ?? const <WeeklyCategory>[];
    final planDefinitions = plans?.plans ?? const <PlanDefinition>[];
    final occurrences = plans?.occurrences ?? const <String, String>{};
    final reminders = calendarEvents?.events ?? const <CalendarEvent>[];
    if (tasks.isEmpty &&
        recurringDefinitions.isEmpty &&
        weekly.isEmpty &&
        weeklyCategories.isEmpty &&
        planDefinitions.isEmpty &&
        occurrences.isEmpty && reminders.isEmpty) {
      return null;
    }

    final taskMaps = tasks.map(_taskToJson).toList(growable: false);
    final recurringMaps =
        recurringDefinitions.map(_recurringToJson).toList(growable: false);
    final weeklyMaps = weekly.map((task) => task.toJson()).toList();
    final planMaps = planDefinitions.map((plan) => plan.toJson()).toList();
    final occurrenceMaps = [
      for (final entry in occurrences.entries)
        {'key': entry.key, 'taskId': entry.value},
    ];
    final payload = <String, dynamic>{
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'tasks': taskMaps,
      'completedTasks': taskMaps
          .where((task) => task['status'] == TaskStatus.completed.name)
          .toList(growable: false),
      'recurringDefinitions': recurringMaps,
      if (weeklyTasks != null) 'weeklyTasks': weeklyMaps,
      if (weeklyTasks != null)
        'weeklyCategories':
            weeklyCategories.map((category) => category.toJson()).toList(),
      if (plans != null) 'plans': planMaps,
      if (plans != null) 'planOccurrences': occurrenceMaps,
      if (calendarEvents != null)
        'reminderEvents': reminders.map((event) => event.toBackupJson()).toList(),
      'hiveRecords': [
        ...taskMaps.map((value) => {
              'box': 'tasks',
              'type': 'Task',
              'key': value['id'],
              'value': value,
            }),
        ...recurringMaps.map((value) => {
              'box': 'recurring_tasks',
              'type': 'RecurringTask',
              'key': value['id'],
              'value': value,
            }),
        if (weeklyTasks != null) ...weekly.map(weeklyHiveRecord),
        if (weeklyTasks != null)
          ...weeklyCategories.map(weeklyCategoryHiveRecord),
        if (plans != null) ...planDefinitions.map(planHiveRecord),
        if (plans != null)
          ...occurrences.entries
              .map((entry) => planOccurrenceHiveRecord(entry.key, entry.value)),
      ],
      // The current app stores user preferences on task and recurring records.
      // Keep this explicit so future settings boxes can be added without changing
      // the export schema.
      'settings': <String, dynamic>{},
      'notificationPreferences': {
        'tasks': tasks.map(_notificationPreferences).toList(growable: false),
        'recurringDefinitions': recurringDefinitions
            .map(_recurringNotificationPreferences)
            .toList(growable: false),
      },
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<ExportResult> exportAndShare(
    StorageService storage, {
    WeeklyTaskService? weeklyTasks,
    PlanService? plans,
    CalendarEventService? calendarEvents,
  }) async {
    final contents = encodeBackup(
      storage,
      weeklyTasks: weeklyTasks,
      plans: plans,
      calendarEvents: calendarEvents,
    );
    if (contents == null) return const ExportResult(ExportStatus.noData);
    final created = await BackupLibrary.instance.createNew(
      name: timestampedBackupName(DateTime.now()),
      contents: contents,
    );
    return shareExisting(created.sourceUri ?? created.path, created.name);
  }

  Future<ExportResult> shareExisting(String? path, String fileName) async {
    if (path == null || path.isEmpty || kIsWeb) {
      return const ExportResult(ExportStatus.unavailable);
    }
    await _channel.invokeMethod<void>('shareFile', <String, dynamic>{
      'path': path,
      'fileName': fileName,
      'mimeType': 'application/json',
      'title': 'Twince backup',
    });
    return const ExportResult(ExportStatus.shared);
  }

  Map<String, dynamic> _taskToJson(Task task) => {
        'id': task.id,
        'title': task.title,
        'description': task.description,
        'category': task.category.name,
        'status': task.status.name,
        'isTimeBound': task.isTimeBound,
        'targetDate': task.targetDate.toIso8601String(),
        'startTime': task.startTime.toIso8601String(),
        'endTime': task.endTime.toIso8601String(),
        'reminderIntervalMinutes': task.reminderIntervalMinutes,
        'createdAt': task.createdAt.toIso8601String(),
        'completedAt': task.completedAt?.toIso8601String(),
        'recurringDefinitionId': task.recurringDefinitionId,
        'customNotificationMessage': task.customNotificationMessage,
        'notificationSoundId': task.notificationSoundId,
        'customSystemSoundUri': task.customSystemSoundUri,
        'notificationTimerOptions':
            task.notificationTimerOptions.map((option) => option.name).toList(),
        'isAlarm': task.isAlarm,
        'alarmSoundType': task.alarmSoundType.name,
        'alarmSoundId': task.alarmSoundId,
        'alarmSoundUri': task.alarmSoundUri,
      };

  Map<String, dynamic> _recurringToJson(RecurringTask task) => {
        'id': task.id,
        'title': task.title,
        'description': task.description,
        'category': task.category.name,
        'weekdays': task.weekdays,
        'firstDate': task.firstDate.toIso8601String(),
        'startTime': task.startTime.toIso8601String(),
        'endTime': task.endTime.toIso8601String(),
        'isTimeBound': task.isTimeBound,
        'reminderIntervalMinutes': task.reminderIntervalMinutes,
        'createdAt': task.createdAt.toIso8601String(),
        'generatedThrough': task.generatedThrough?.toIso8601String(),
        'customNotificationMessage': task.customNotificationMessage,
        'notificationSoundId': task.notificationSoundId,
        'customSystemSoundUri': task.customSystemSoundUri,
        'notificationTimerOptions':
            task.notificationTimerOptions.map((option) => option.name).toList(),
        'isAlarm': task.isAlarm,
        'alarmSoundType': task.alarmSoundType.name,
        'alarmSoundId': task.alarmSoundId,
        'alarmSoundUri': task.alarmSoundUri,
      };

  Map<String, dynamic> _notificationPreferences(Task task) => {
        'taskId': task.id,
        'soundId': task.notificationSoundId,
        'customSystemSoundUri': task.customSystemSoundUri,
        'timerOptions':
            task.notificationTimerOptions.map((option) => option.name).toList(),
        'customMessage': task.customNotificationMessage,
        'isAlarm': task.isAlarm,
        'alarmSoundType': task.alarmSoundType.name,
        'alarmSoundId': task.alarmSoundId,
        'alarmSoundUri': task.alarmSoundUri,
      };

  Map<String, dynamic> _recurringNotificationPreferences(RecurringTask task) =>
      {
        'recurringDefinitionId': task.id,
        'soundId': task.notificationSoundId,
        'customSystemSoundUri': task.customSystemSoundUri,
        'timerOptions':
            task.notificationTimerOptions.map((option) => option.name).toList(),
        'customMessage': task.customNotificationMessage,
        'isAlarm': task.isAlarm,
        'alarmSoundType': task.alarmSoundType.name,
        'alarmSoundId': task.alarmSoundId,
        'alarmSoundUri': task.alarmSoundUri,
      };
}
