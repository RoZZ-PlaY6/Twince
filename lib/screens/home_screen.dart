import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/task.dart';
import '../services/browser_notification.dart';
import '../services/backup_library.dart';
import '../services/calendar_event_service.dart';
import '../services/export_service.dart';
import '../services/notification_service.dart';
import '../services/plan_service.dart';
import '../services/storage_service.dart';
import '../services/user_preferences_service.dart';
import '../services/weekly_task_service.dart';
import '../theme/app_theme.dart';
import '../theme/twince_theme.dart';
import '../widgets/material_icon.dart';
import '../widgets/history_record_icon.dart';
import '../widgets/task_card.dart';
import '../widgets/test_notification_dialog.dart';
import '../widgets/export_backup_button.dart';
import 'add_task_bottom_sheet.dart';
import 'analytics_screen.dart';
import 'history_screen.dart';
import 'plan_screen.dart';
import 'reminder_screen.dart';
import 'settings_screen.dart';
import 'weekly_tasks_screen.dart';

@visibleForTesting
List<Task> activeAlarmedTasks(List<Task> tasks, {DateTime? now}) {
  final current = now ?? DateTime.now();
  return tasks
      .where((task) =>
          task.status == TaskStatus.pending &&
          task.isAlarm &&
          task.endTime.isAfter(current))
      .toList();
}

@visibleForTesting
List<Task> standardTasksByStatus(List<Task> tasks, TaskStatus status) =>
    tasks.where((task) => task.status == status).toList();

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey _addTaskButtonKey = GlobalKey();
  int _destination = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await BackupLibrary.instance.ensureAndroidFolder();
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$error')),
          );
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          extendBody: true,
          backgroundColor: AppTheme.isChristmas(context)
              ? Colors.transparent
              : const Color(0xFF030A19),
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(_destination == 0 ? 112 : 64),
            child: _glassTopBar(context),
          ),
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (!AppTheme.isChristmas(context))
                const ColoredBox(color: Color(0xFF030A19)),
              if (!AppTheme.isChristmas(context))
                const IgnorePointer(
                    child: CustomPaint(painter: _NeonWavePainter())),
              Consumer<StorageService>(
                builder: (context, storage, _) {
                  final tasks = storage.getAllTasks();
                  if (_destination == 2) {
                    return const PlanScreen();
                  }
                  if (_destination == 1) {
                    return WeeklyTasksScreen(addButtonKey: _addTaskButtonKey);
                  }
                  if (_destination == 3) return const SettingsScreen();
                  if (_destination == 4) return const ReminderScreen();
                  return TabBarView(children: [
                    _taskList(context, storage, tasks, TaskStatus.pending),
                    _taskList(context, storage, tasks, TaskStatus.completed),
                    _taskList(context, storage, tasks, TaskStatus.failed),
                  ]);
                },
              ),
            ],
          ),
          floatingActionButton: _destination == 3 || _destination == 4
              ? null
              : Container(
                  key: _addTaskButtonKey,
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
                    onPressed: () {
                      if (_destination == 2) {
                        showAddPlanFlow(context);
                      } else if (_destination == 1) {
                        showWeeklyTaskSheet(context);
                      } else {
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          builder: (_) => AddTaskBottomSheet(
                            storage: context.read<StorageService>(),
                            initialAlarmEnabled: false,
                          ),
                        );
                      }
                    },
                    icon: const MaterialIcon(Icons.add_rounded),
                    label: Text(
                      _destination == 2
                          ? 'Add Plan'
                          : _destination == 1
                              ? 'Add Weekly Task'
                              : 'Add task',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
          bottomNavigationBar: _glassBottomNavigation(),
        ),
      );

  Widget _glassTopBar(BuildContext context) => ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.isChristmas(context)
                  ? const Color(0xB3120D27)
                  : const Color(0xFF030A19),
              border: Border(
                bottom: BorderSide(
                  color: AppTheme.cyan.withValues(alpha: 0.65),
                  width: 1.2,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.cyan.withValues(alpha: 0.2),
                  blurRadius: 18,
                ),
                BoxShadow(
                  color: AppTheme.purple.withValues(alpha: 0.25),
                  blurRadius: 24,
                  offset: const Offset(12, 5),
                ),
              ],
            ),
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  SizedBox(
                    height: 58,
                    child: Row(
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(left: 18),
                          child: _TwinceWordmark(),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: _topActions(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ),
                  ),
                  if (_destination == 0)
                    Expanded(
                      child: TabBar(
                        indicatorSize: TabBarIndicatorSize.tab,
                        indicatorPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 4),
                        indicator: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          gradient: LinearGradient(
                            colors: [
                              AppTheme.blue.withValues(alpha: 0.05),
                              AppTheme.purple.withValues(alpha: 0.2),
                            ],
                          ),
                          border: Border(
                            bottom: BorderSide(
                              color: AppTheme.purple.withValues(alpha: 0.95),
                              width: 3,
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.purple.withValues(alpha: 0.45),
                              blurRadius: 16,
                            ),
                          ],
                        ),
                        labelColor: Colors.white,
                        unselectedLabelColor: Colors.white70,
                        tabs: const [
                          Tab(text: 'Active'),
                          Tab(text: 'Completed'),
                          Tab(text: 'Failed'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _glassBottomNavigation() => SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(4, 0, 4, 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              height: 70,
              decoration: BoxDecoration(
                color: AppTheme.isChristmas(context)
                    ? const Color(0xE6211344)
                    : const Color(0xDE0A162D),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: AppTheme.cyan.withValues(alpha: 0.62),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.cyan.withValues(alpha: 0.18),
                    blurRadius: 18,
                  ),
                ],
              ),
              child: Row(children: _bottomDestinations()),
            ),
          ),
        ),
      );

  List<Widget> _topActions() => [
        IconButton(
          tooltip: 'Analytics',
          visualDensity: VisualDensity.compact,
          icon:
              const MaterialIcon(Icons.insights_outlined, color: AppTheme.cyan),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
                builder: (_) => const AnalyticsScreen(embedded: false)),
          ),
        ),
        IconButton(
          tooltip: 'Import Backup',
          visualDensity: VisualDensity.compact,
          icon:
              const MaterialIcon(Icons.restore_outlined, color: AppTheme.cyan),
          onPressed: () => openImportBackup(context),
        ),
        IconButton(
          tooltip: 'Export Data',
          visualDensity: VisualDensity.compact,
          icon: const MaterialIcon(Icons.backup_outlined, color: AppTheme.cyan),
          onPressed: () => openExportBackup(context, onExport: _exportData),
        ),
        IconButton(
          tooltip: 'History',
          visualDensity: VisualDensity.compact,
          icon: const HistoryRecordIcon(color: AppTheme.cyan),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
          ),
        ),
        IconButton(
          tooltip: 'Test notification',
          visualDensity: VisualDensity.compact,
          icon: const MaterialIcon(Icons.notifications_outlined,
              color: AppTheme.cyan),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) =>
                TestNotificationDialog(onSend: _sendTestNotification),
          ),
        ),
      ];

  List<Widget> _bottomDestinations() => [
        _bottomItem(
          index: 3,
          label: 'Settings',
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings_rounded,
        ),
        _bottomItem(
          index: 0,
          label: 'Tasks',
          icon: Icons.task_alt_outlined,
          selectedIcon: Icons.task_alt_rounded,
        ),
        _bottomItem(
          index: 1,
          label: 'Weekly Tasks',
          icon: Icons.date_range_outlined,
          selectedIcon: Icons.date_range_rounded,
        ),
        _bottomItem(
          index: 2,
          label: 'Plan',
          icon: Icons.event_note_outlined,
          selectedIcon: Icons.event_note_rounded,
        ),
        _bottomItem(
          index: 4,
          label: 'Reminder',
          icon: Icons.event_outlined,
          selectedIcon: Icons.event,
        ),
      ];

  Widget _bottomItem({
    int? index,
    required String label,
    required IconData icon,
    required IconData selectedIcon,
    VoidCallback? onPressed,
  }) {
    final selected = index != null && _destination == index;
    return Expanded(
      child: InkWell(
        onTap: onPressed ?? () => setState(() => _destination = index!),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: selected
                    ? LinearGradient(
                        colors: [
                          AppTheme.blue.withValues(alpha: 0.22),
                          AppTheme.purple.withValues(alpha: 0.38),
                        ],
                      )
                    : null,
                border: selected
                    ? Border.all(color: AppTheme.purple.withValues(alpha: 0.5))
                    : null,
              ),
              child: MaterialIcon(
                selected ? selectedIcon : icon,
                size: 20,
                color: selected ? Colors.white : Colors.white70,
              ),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: selected ? 4 : 3,
              height: selected ? 4 : 3,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected
                    ? AppTheme.cyan
                    : Colors.white.withValues(alpha: 0.18),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: AppTheme.cyan.withValues(alpha: 0.7),
                          blurRadius: 7,
                        )
                      ]
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _taskList(BuildContext context, StorageService storage,
      List<Task> tasks, TaskStatus status) {
    if (status == TaskStatus.pending) {
      final plans = context.watch<PlanService?>();
      final planTaskIds = plans?.occurrences.values.toSet() ?? <String>{};
      return ListenableBuilder(
        listenable: UserPreferencesService.instance,
        builder: (context, _) {
          final preferences = UserPreferencesService.instance;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ChoiceChip(
                    key: const ValueKey('show-plan-tasks-filter'),
                    label: const Text('Plan tasks'),
                    avatar: MaterialIcon(
                      preferences.showPlanTasks
                          ? Icons.check_rounded
                          : Icons.view_list_outlined,
                      size: 20,
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                    showCheckmark: false,
                    selected: preferences.showPlanTasks,
                    onSelected: preferences.saveShowPlanTasks,
                    backgroundColor: preferences.appTheme == TwinceThemeId.midnight
                        ? const Color(0xC4102139)
                        : Theme.of(context).colorScheme.surface,
                    selectedColor: Theme.of(context)
                        .colorScheme
                        .secondary
                        .withValues(alpha: 0.2),
                    side: BorderSide(
                      color: Theme.of(context)
                          .colorScheme
                          .secondary
                          .withValues(alpha: 0.3),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _taskSections(
                  context,
                  storage,
                  tasks.where((task) => preferences.showPlanTasks ||
                      !planTaskIds.contains(task.id)).toList(),
                  status,
                ),
              ),
            ],
          );
        },
      );
    }
    return _taskSections(context, storage, tasks, status);
  }

  Widget _taskSections(BuildContext context, StorageService storage,
      List<Task> tasks, TaskStatus status) {
    final filtered = standardTasksByStatus(tasks, status);
    if (filtered.isEmpty) {
      return Center(
        child: Text(
          status == TaskStatus.pending
              ? 'No active tasks yet'
              : status == TaskStatus.completed
                  ? 'Nothing completed yet'
                  : 'No failed tasks',
          style: const TextStyle(color: Colors.white54),
        ),
      );
    }
    // Keep Hive occurrences independent; group only their presentation here.
    final occurrencesByDefinition = <String, List<Task>>{};
    for (final task in filtered) {
      final definitionId = task.recurringDefinitionId;
      if (definitionId != null) {
        occurrencesByDefinition.putIfAbsent(definitionId, () => []).add(task);
      }
    }
    final entries = <Object>[];
    final addedGroups = <String>{};
    for (final task in filtered) {
      final definitionId = task.recurringDefinitionId;
      final occurrences = occurrencesByDefinition[definitionId];
      if (definitionId != null && occurrences != null) {
        if (addedGroups.add(definitionId)) {
          entries.add(_RecurringOccurrences(definitionId, occurrences));
        }
      } else {
        entries.add(task);
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 104),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        if (entry is Task) return _taskCard(context, storage, entry);
        final group = entry as _RecurringOccurrences;
        final definition = storage.getRecurringTaskById(group.definitionId);
        const weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        final weekdays = definition?.weekdays
                .map((day) => weekdayNames[day - 1])
                .join(' · ') ??
            '';
        final count = group.occurrences.length;
        final statusLabel = switch (status) {
          TaskStatus.pending => 'active',
          TaskStatus.completed => 'completed',
          TaskStatus.failed => 'failed',
        };
        final accent = switch (status) {
          TaskStatus.pending => AppTheme.cyan,
          TaskStatus.completed => AppTheme.completed,
          TaskStatus.failed => AppTheme.failed,
        };
        return Container(
          key: ValueKey('recurring-${status.name}-${group.definitionId}'),
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: const Color(0xB5102139),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: accent.withValues(alpha: 0.9),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.28),
                blurRadius: 16,
              ),
              BoxShadow(
                color: AppTheme.purple.withValues(alpha: 0.15),
                blurRadius: 26,
                offset: const Offset(10, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            key: PageStorageKey(
                'recurring-${status.name}-${group.definitionId}'),
            leading: MaterialIcon(Icons.repeat_rounded, color: accent),
            iconColor: accent,
            collapsedIconColor: accent,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    definition?.title ?? group.occurrences.first.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (definition != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    icon: const MaterialIcon(Icons.edit_rounded, size: 18),
                    label: const Text('Edit all'),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (_) => AddTaskBottomSheet(
                        storage: storage,
                        task: group.occurrences.first,
                        editAll: true,
                      ),
                    ),
                  ),
                PopupMenuButton<String>(
                  tooltip: 'Recurring task actions',
                  icon: const MaterialIcon(Icons.more_vert_rounded, size: 20),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'deleteAll',
                      child: Row(children: [
                        MaterialIcon(Icons.delete_outline_rounded, size: 18),
                        SizedBox(width: 8),
                        Text('Delete all'),
                      ]),
                    ),
                  ],
                  onSelected: (_) => _confirmDeleteRecurring(
                      context, storage, group.definitionId),
                ),
              ],
            ),
            subtitle: Text(
              [if (weekdays.isNotEmpty) weekdays, '$count $statusLabel']
                  .join('  ·  '),
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            children: [
              for (final occurrence in group.occurrences) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Text(
                      MaterialLocalizations.of(context)
                          .formatMediumDate(occurrence.targetDate),
                      style: TextStyle(color: accent),
                    ),
                  ),
                ),
                _taskCard(context, storage, occurrence),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteRecurring(
      BuildContext context, StorageService storage, String id) async {
    final confirmed = await confirmDeleteAllOccurrences(context);
    if (confirmed == true && context.mounted) {
      await _perform(context, storage.deleteRecurringTask(id));
    }
  }

  Widget _taskCard(BuildContext context, StorageService storage, Task task) {
    return TaskCard(
      key: ValueKey(task.id),
      task: task,
      onToggle: () => _perform(context, storage.toggleTaskCompleted(task.id)),
      onDelete: () => _perform(context, storage.deleteTask(task.id)),
      onExpire: () => _perform(context, storage.markTaskFailed(task.id)),
      onEdit: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => AddTaskBottomSheet(storage: storage, task: task),
      ),
    );
  }

  Future<bool> _sendTestNotification(String title, String body) async {
    if (kIsWeb) return showBrowserNotification(title, body);
    return NotificationService.instance.showTest(title, body);
  }

  Future<void> _exportData() async {
    String message;
    try {
      final storage = context.read<StorageService>();
      final result = await ExportService.instance.exportAndShare(
        storage,
        weeklyTasks: context.read<WeeklyTaskService>(),
        plans: context.read<PlanService>(),
        calendarEvents: context.read<CalendarEventService>(),
      );
      message = switch (result.status) {
        ExportStatus.shared => 'Backup created and shared.',
        ExportStatus.noData => 'No data to back up.',
        ExportStatus.unavailable => 'Export is unavailable on this platform.',
      };
    } catch (error) {
      message = 'Backup failed: $error';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _perform(BuildContext context, Future<void> action) async {
    try {
      await action;
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Task action failed: $error')));
      }
    }
  }
}

@visibleForTesting
Future<bool> confirmDeleteAllOccurrences(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete recurring task?'),
      content: const Text(
          'All occurrences of this recurring task, including completed and failed ones, will be deleted.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete all')),
      ],
    ),
  );
  return confirmed == true;
}

class _RecurringOccurrences {
  const _RecurringOccurrences(this.definitionId, this.occurrences);

  final String definitionId;
  final List<Task> occurrences;
}

class _TwinceWordmark extends StatefulWidget {
  const _TwinceWordmark();

  @override
  State<_TwinceWordmark> createState() => _TwinceWordmarkState();
}

class _TwinceWordmarkState extends State<_TwinceWordmark>
    with SingleTickerProviderStateMixin {
  static const _style = TextStyle(
    fontFamily: AppTheme.englishFontFamily,
    fontWeight: FontWeight.w900,
    letterSpacing: 0.935,
    fontSize: 17,
    color: Colors.white,
  );
  static const _gradient = LinearGradient(
    colors: [
      Color(0xFF00DFF3),
      Color(0xFF237CFF),
      Color(0xFF854BFF),
      Color(0xFFFF3DF2),
      Color(0xFF237CFF),
      Color(0xFF00DFF3),
      Color(0xFF237CFF),
      Color(0xFF854BFF),
      Color(0xFFFF3DF2),
      Color(0xFF237CFF),
      Color(0xFF00DFF3),
    ],
    stops: [0, .1, .2, .3, .4, .5, .6, .7, .8, .9, 1],
    tileMode: TileMode.repeated,
  );

  late final AnimationController _cycle;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _cycle = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 13),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduce) return;
    _reduceMotion = reduce;
    if (reduce) {
      _cycle.stop();
      _cycle.value = 0;
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  Shader _shader(Rect bounds) {
    final shift = bounds.width * _cycle.value;
    return _gradient.createShader(Rect.fromLTWH(
      bounds.left - shift,
      bounds.top,
      bounds.width * 2,
      bounds.height,
    ));
  }

  Color _glow(List<Color> colors) {
    final position = _cycle.value * 4;
    final index = position.floor().clamp(0, 3);
    return Color.lerp(colors[index], colors[index + 1],
        Curves.easeInOut.transform(position - index))!;
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _cycle,
        builder: (context, child) => Stack(
          clipBehavior: Clip.none,
          children: [
            ExcludeSemantics(
              child: Text(
                'TWINCE',
                textDirection: TextDirection.ltr,
                maxLines: 1,
                style: _style.copyWith(color: Colors.transparent, shadows: [
                  Shadow(
                    color: _glow(const [
                      Color(0x4000DFF3),
                      Color(0x40237CFF),
                      Color(0x3D854BFF),
                      Color(0x3D237CFF),
                      Color(0x4000DFF3)
                    ]),
                    blurRadius: 3,
                  ),
                  Shadow(
                    color: _glow(const [
                      Color(0x29237CFF),
                      Color(0x29854BFF),
                      Color(0x1FFF3DF2),
                      Color(0x2900DFF3),
                      Color(0x29237CFF)
                    ]),
                    blurRadius: 7,
                  ),
                ]),
              ),
            ),
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: _shader,
              child: child,
            ),
          ],
        ),
        child: const Text('TWINCE',
            textDirection: TextDirection.ltr, maxLines: 1, style: _style),
      ),
    );
  }
}

class _NeonWavePainter extends CustomPainter {
  const _NeonWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final ambient = Paint()
      ..shader = RadialGradient(
        colors: [
          AppTheme.blue.withValues(alpha: 0.13),
          AppTheme.purple.withValues(alpha: 0.04),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.72, size.height * 0.38),
          radius: size.longestSide * 0.58,
        ),
      );
    canvas.drawRect(Offset.zero & size, ambient);
  }

  @override
  bool shouldRepaint(covariant _NeonWavePainter oldDelegate) => false;
}
