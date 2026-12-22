import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'screens/home_screen.dart';
import 'services/notification_service.dart';
import 'services/alarm_service.dart';
import 'services/reminder_scheduler_service.dart';
import 'services/storage_service.dart';
import 'services/plan_service.dart';
import 'services/time_watcher_service.dart';
import 'services/user_preferences_service.dart';
import 'services/week_cycle_service.dart';
import 'services/weekly_task_service.dart';
import 'services/calendar_event_service.dart';
import 'theme/app_theme.dart';
import 'theme/twince_theme.dart';
import 'theme/christmas_background.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize timezone database (required before using tz.local)
  await UserPreferencesService.instance.init();
  tz.initializeTimeZones();

  try {
    // Initialize NotificationService on all platforms
    final notifications = NotificationService.instance;
    await notifications.initialize();

    final storage = await StorageService.initialize(
      notifications,
      alarms: AlarmService.instance,
    );
    await storage.reconcile();
    final weekCycle = await WeekCycleService.load();
    final plans = await PlanService.initialize(storage, cycle: weekCycle);
    final weeklyTasks = await WeeklyTaskService.initialize();
    final calendarEvents = await CalendarEventService.initialize();

    // Initialize and start the foreground reminder scheduler
    final reminderScheduler = ReminderSchedulerService(
      storage: storage,
      notifications: notifications,
    )..start();

    runApp(TwinceApp(
      storage: storage,
      plans: plans,
      weekCycle: weekCycle,
      weeklyTasks: weeklyTasks,
      calendarEvents: calendarEvents,
      reminderScheduler: reminderScheduler,
    ));
  } catch (error) {
    // A persistent storage failure should show a recoverable screen, not a
    // blank browser tab or an uncaught error before the first frame.
    runApp(_StartupFailureApp(error: error));
  }
}

class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Twince',
        theme: AppTheme.dark,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 16),
                  const Text('Twince could not start.'),
                  const SizedBox(height: 8),
                  Text('$error', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: main, child: const Text('Try again')),
                ],
              ),
            ),
          ),
        ),
      );
}

class TwinceApp extends StatefulWidget {
  const TwinceApp({
    super.key,
    required this.storage,
    required this.plans,
    required this.weekCycle,
    required this.weeklyTasks,
    required this.calendarEvents,
    required this.reminderScheduler,
  });
  final StorageService storage;
  final PlanService plans;
  final WeekCycleService weekCycle;
  final WeeklyTaskService weeklyTasks;
  final CalendarEventService calendarEvents;
  final ReminderSchedulerService reminderScheduler;

  @override
  State<TwinceApp> createState() => _TwinceAppState();
}

class _TwinceAppState extends State<TwinceApp> with WidgetsBindingObserver {
  late final TimeWatcherService _watcher;
  late final ReminderSchedulerService _reminderScheduler;

  @override
  void initState() {
    super.initState();
    _watcher = TimeWatcherService(widget.storage)..start();
    _reminderScheduler = widget.reminderScheduler;
    WidgetsBinding.instance.addObserver(this);
    widget.weekCycle.start();
    AlarmService.instance.listenForRestarts(widget.storage);
    unawaited(AlarmService.instance.consumePendingRestarts(widget.storage));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.storage.reconcile();
      widget.weekCycle.refresh();
      widget.plans.generateUpcoming();
      widget.weeklyTasks.reconcileWeek();
      unawaited(AlarmService.instance.consumePendingRestarts(widget.storage));
    }
  }

  @override
  void dispose() {
    _watcher.dispose();
    _reminderScheduler.dispose();
    widget.plans.dispose();
    widget.weekCycle.dispose();
    widget.weeklyTasks.dispose();
    widget.calendarEvents.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: widget.storage),
          ChangeNotifierProvider.value(value: widget.plans),
          ChangeNotifierProvider.value(value: widget.weekCycle),
          ChangeNotifierProvider.value(value: widget.weeklyTasks),
          ChangeNotifierProvider.value(value: widget.calendarEvents),
        ],
        child: ListenableBuilder(
          listenable: UserPreferencesService.instance,
          builder: (context, _) => MaterialApp(
            title: 'Twince',
            debugShowCheckedModeBanner: false,
            theme: UserPreferencesService.instance.appTheme.themeData,
            builder: (context, child) =>
                UserPreferencesService.instance.appTheme ==
                        TwinceThemeId.christmas
                    ? Stack(fit: StackFit.expand, children: [
                        const ChristmasBackground(),
                        if (child != null) child,
                      ])
                    : child ?? const SizedBox.shrink(),
            home: const HomeScreen(),
          ),
        ),
      );
}
