import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/recurring_task.dart';
import '../models/task.dart';
import 'backup_library.dart';
import 'backup_sections.dart';
import 'calendar_event_service.dart';
import 'import_service.dart';
import 'plan_service.dart';
import 'storage_service.dart';
import 'weekly_task_service.dart';

class ImportService {
  ImportService._();
  static final instance = ImportService._();
  static const _channel = MethodChannel('twince/import');

  Future<ImportResult> importFromJson(
    StorageService storage,
    String jsonContent, {
    WeeklyTaskService? weeklyTasks,
    PlanService? plans,
    CalendarEventService? calendarEvents,
  }) async {
    Map<String, dynamic> payload;
    try {
      payload = jsonDecode(jsonContent) as Map<String, dynamic>;
    } catch (e) {
      return const ImportResult(ImportStatus.invalidFormat);
    }

    // Validate schema version
    final schemaVersion = payload['schemaVersion'] as int?;
    if (schemaVersion == null || schemaVersion > 1) {
      return const ImportResult(ImportStatus.invalidFormat);
    }

    List<Map<String, dynamic>>? reminders;
    try {
      if (payload.containsKey('reminderEvents')) {
        reminders = CalendarEventService.validateBackup(payload['reminderEvents']);
        if (calendarEvents == null) return const ImportResult(ImportStatus.unavailable);
      }
    } catch (_) {
      return const ImportResult(ImportStatus.invalidFormat);
    }
    final hiveRecords = payload['hiveRecords'] as List?;
    if (hiveRecords == null || (hiveRecords.isEmpty && (reminders == null || reminders.isEmpty))) {
      return const ImportResult(ImportStatus.noData);
    }

    int tasksImported = 0;
    int recurringImported = 0;

    try {
      // First, clear existing data
      await storage.clearAllData();

      // Import tasks and recurring tasks from hiveRecords
      for (final record in hiveRecords) {
        final box = record['box'] as String?;
        final type = record['type'] as String?;
        final key = record['key'] as String?;
        final value = record['value'] as Map<String, dynamic>?;

        if (box == null || type == null || key == null || value == null) {
          continue;
        }

        if (box == 'tasks' && type == 'Task') {
          try {
            final task = _jsonToTask(value);
            await storage.addTask(task);
            tasksImported++;
          } catch (e) {
            debugPrint('Failed to import task $key: $e');
          }
        } else if (box == 'recurring_tasks' && type == 'RecurringTask') {
          try {
            final recurringTask = _jsonToRecurringTask(value);
            await storage.addRecurringTask(recurringTask);
            recurringImported++;
          } catch (e) {
            debugPrint('Failed to import recurring task $key: $e');
          }
        }
      }

      // Regenerate recurring instances after import
      await storage.generateRecurringInstances();
      await storage.reconcile();
      await restoreBackupSections(
        payload,
        weeklyTasks: weeklyTasks,
        plans: plans,
      );

      final reminderWarning = reminders != null &&
          !await calendarEvents!.restoreBackup(reminders);
      return ImportResult(
        ImportStatus.success,
        tasksImported: tasksImported,
        recurringImported: recurringImported,
        reminderNotificationWarning: reminderWarning,
      );
    } catch (e) {
      debugPrint('Import failed: $e');
      return const ImportResult(ImportStatus.invalidFormat);
    }
  }

  Future<ImportResult> pickAndImport(
    StorageService storage, {
    WeeklyTaskService? weeklyTasks,
    PlanService? plans,
    CalendarEventService? calendarEvents,
  }) async {
    try {
      final picked =
          Platform.isAndroid ? await _pickAndroid() : await _pickDesktop();
      if (picked == null) return const ImportResult(ImportStatus.cancelled);
      final imported = await importFromJson(
        storage,
        picked.content,
        weeklyTasks: weeklyTasks,
        plans: plans,
        calendarEvents: calendarEvents,
      );
      if (imported.status != ImportStatus.success) return imported;
      String? backupName;
      var backupWritable = false;
      try {
        final active = await BackupLibrary.instance.rememberImport(
          suggestedName: picked.name,
          contents: picked.content,
          externalPath: picked.path,
          sourceUri: picked.uri,
        );
        backupName = active.name;
        backupWritable = active.canUpdate;
      } catch (error) {
        debugPrint('Imported data, but could not remember the file: $error');
      }
      return ImportResult(
        ImportStatus.success,
        tasksImported: imported.tasksImported,
        recurringImported: imported.recurringImported,
        backupName: backupName,
        backupWritable: backupWritable,
        reminderNotificationWarning: imported.reminderNotificationWarning,
      );
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') {
        return const ImportResult(ImportStatus.cancelled);
      }
      debugPrint('Platform exception during import: ${e.message}');
      return const ImportResult(ImportStatus.unavailable);
    } catch (e) {
      debugPrint('Import failed: $e');
      return const ImportResult(ImportStatus.invalidFormat);
    }
  }

  Future<_PickedBackup?> _pickAndroid() async {
    final result = await _channel.invokeMethod<Object>(
      'pickAndReadFile',
      <String, dynamic>{
        'allowedExtensions': ['json'],
        'mimeType': 'application/json',
      },
    );
    if (result is String && result.isNotEmpty) {
      return _PickedBackup(content: result, name: 'twince_backup.json');
    }
    if (result is Map) {
      final content = result['content'] as String?;
      if (content == null || content.isEmpty) return null;
      return _PickedBackup(
        content: content,
        name: result['name'] as String? ?? 'twince_backup.json',
        uri: result['uri'] as String?,
      );
    }
    return null;
  }

  Future<_PickedBackup?> _pickDesktop() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    final file = result?.files.singleOrNull;
    if (file == null) return null;
    final bytes = file.bytes;
    final content = bytes != null && bytes.isNotEmpty
        ? utf8.decode(bytes)
        : file.path == null
            ? null
            : await File(file.path!).readAsString();
    if (content == null || content.isEmpty) return null;
    return _PickedBackup(
      content: content,
      name: file.name,
      path: file.path,
    );
  }

  Task _jsonToTask(Map<String, dynamic> json) {
    return Task(
      id: json['id'] as String,
      title: json['title'] as String,
      description: json['description'] as String? ?? '',
      category: TaskCategoryX.fromString(json['category'] as String? ?? 'etc'),
      status: TaskStatus.values.byName(json['status'] as String? ?? 'pending'),
      isTimeBound: json['isTimeBound'] as bool? ?? true,
      targetDate: DateTime.parse(json['targetDate'] as String),
      startTime: DateTime.parse(json['startTime'] as String),
      endTime: DateTime.parse(json['endTime'] as String),
      reminderIntervalMinutes: json['reminderIntervalMinutes'] as int? ?? 60,
      createdAt: DateTime.parse(json['createdAt'] as String),
      completedAt: json['completedAt'] != null
          ? DateTime.parse(json['completedAt'] as String)
          : null,
      recurringDefinitionId: json['recurringDefinitionId'] as String?,
      customNotificationMessage: json['customNotificationMessage'] as String?,
      notificationSoundId:
          json['notificationSoundId'] as String? ?? 'cyber_pulse',
      customSystemSoundUri: json['customSystemSoundUri'] as String?,
      notificationTimerOptions: (json['notificationTimerOptions'] as List?)
              ?.map((e) => NotificationTimerOption.values.byName(e as String))
              .toSet() ??
          const {},
      isAlarm: json['isAlarm'] as bool? ?? false,
      alarmSoundType: _alarmSoundType(json['alarmSoundType']),
      alarmSoundId: json['alarmSoundId'] as String? ?? 'cyber_pulse',
      alarmSoundUri: json['alarmSoundUri'] as String?,
    );
  }

  RecurringTask _jsonToRecurringTask(Map<String, dynamic> json) {
    return RecurringTask(
      id: json['id'] as String,
      title: json['title'] as String,
      description: json['description'] as String? ?? '',
      category: TaskCategoryX.fromString(json['category'] as String? ?? 'etc'),
      weekdays: (json['weekdays'] as List?)?.cast<int>() ?? [],
      firstDate: DateTime.parse(json['firstDate'] as String),
      startTime: DateTime.parse(json['startTime'] as String),
      endTime: DateTime.parse(json['endTime'] as String),
      isTimeBound: json['isTimeBound'] as bool? ?? true,
      reminderIntervalMinutes: json['reminderIntervalMinutes'] as int? ?? 60,
      createdAt: DateTime.parse(json['createdAt'] as String),
      generatedThrough: json['generatedThrough'] != null
          ? DateTime.parse(json['generatedThrough'] as String)
          : null,
      customNotificationMessage: json['customNotificationMessage'] as String?,
      notificationSoundId:
          json['notificationSoundId'] as String? ?? 'cyber_pulse',
      customSystemSoundUri: json['customSystemSoundUri'] as String?,
      notificationTimerOptions: (json['notificationTimerOptions'] as List?)
              ?.map((e) => NotificationTimerOption.values.byName(e as String))
              .toSet() ??
          const {},
      isAlarm: json['isAlarm'] as bool? ?? false,
      alarmSoundType: _alarmSoundType(json['alarmSoundType']),
      alarmSoundId: json['alarmSoundId'] as String? ?? 'cyber_pulse',
      alarmSoundUri: json['alarmSoundUri'] as String?,
    );
  }

  AlarmSoundType _alarmSoundType(Object? value) =>
      AlarmSoundType.values.where((type) => type.name == value).firstOrNull ??
      AlarmSoundType.system;
}

class _PickedBackup {
  const _PickedBackup({
    required this.content,
    required this.name,
    this.path,
    this.uri,
  });

  final String content;
  final String name;
  final String? path;
  final String? uri;
}
