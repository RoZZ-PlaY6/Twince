import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:twince/models/task.dart';
import 'package:twince/screens/home_screen.dart';
import 'package:twince/services/plan_service.dart';
import 'package:twince/services/storage_service.dart';
import 'package:twince/services/user_preferences_service.dart';
import 'package:twince/theme/app_theme.dart';

class _Tasks extends ChangeNotifier implements StorageService {
  _Tasks(this.tasks);
  final List<Task> tasks;

  @override
  List<Task> getAllTasks() => tasks;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Plans extends ChangeNotifier implements PlanService {
  _Plans(this.occurrences, this.plans);

  @override
  final Map<String, String> occurrences;
  @override
  final List<PlanDefinition> plans;

  void updateLedger(String key, String taskId) {
    occurrences[key] = taskId;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Task _task(String id, String title, {TaskStatus status = TaskStatus.pending}) {
  final day = DateTime(2035, 1, 1);
  return Task(
    id: id,
    title: title,
    status: status,
    isTimeBound: false,
    targetDate: day,
    startTime: day,
    endTime: day.add(const Duration(hours: 1)),
  );
}

Future<void> _pumpHome(WidgetTester tester, _Tasks tasks, _Plans plans) async {
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<StorageService>.value(value: tasks),
      ChangeNotifierProvider<PlanService>.value(value: plans),
    ],
    child: MaterialApp(theme: AppTheme.dark, home: const HomeScreen()),
  ));
  await tester.pump();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await UserPreferencesService.instance.init();
  });

  testWidgets('filters only Active and preserves the plan and preference',
      (tester) async {
    final tasks = _Tasks([
      _task('regular', 'Regular task'),
      _task('plan-task', 'Plan task'),
      _task('completed-plan', 'Completed plan task',
          status: TaskStatus.completed),
    ]);
    final plans = _Plans({
      'plan:entry:2035-01-01': 'plan-task',
      'plan:entry:2035-01-02': 'completed-plan'
    }, [
      PlanDefinition(
        id: 'plan',
        name: 'My plan',
        university: false,
        anchorMonday: DateTime(2035, 1, 1),
        anchorOdd: false,
        entries: const [
          PlanEntry(
            id: 'entry',
            title: 'Plan task',
            description: '',
            weekday: 1,
            weeks: 'both',
            startSecond: 0,
            endSecond: 3600,
            reminderMinutes: 60,
          )
        ],
      ),
    ]);
    addTearDown(tasks.dispose);
    addTearDown(plans.dispose);
    await _pumpHome(tester, tasks, plans);

    expect(find.text('Regular task'), findsOneWidget);
    expect(find.text('Plan task'), findsNothing);
    await tester.tap(find.text('Plan'));
    await tester.pump();
    await tester.tap(find.text('My plan'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Plan task'), findsOneWidget);

    await tester.tap(find.text('Tasks'));
    await tester.pump();
    await tester.tap(find.text('Plan tasks'));
    await tester.pump();
    expect(find.text('Regular task'), findsOneWidget);
    expect(find.text('Plan task'), findsOneWidget);

    await tester.tap(find.text('Plan'));
    await tester.pump();
    await tester.tap(find.text('My plan'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Plan task'), findsOneWidget);
    await tester.tap(find.text('Tasks'));
    await tester.pump();
    await tester.tap(find.text('Plan tasks'));
    await tester.pump();
    await tester.tap(find.text('Completed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Completed plan task'), findsOneWidget);

    await tester.tap(find.text('Active'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Plan tasks'));
    await tester.pump();
    await UserPreferencesService.instance.init();
    expect(UserPreferencesService.instance.showPlanTasks, isTrue);
    await tester.pumpWidget(const SizedBox());
    await _pumpHome(tester, tasks, plans);
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected,
        isTrue);
    expect(find.text('Plan task'), findsOneWidget);
  });

  testWidgets('empty Active list keeps toggle and updates for ledger changes',
      (tester) async {
    final tasks = _Tasks([_task('plan-task', 'Plan task')]);
    final plans = _Plans({'plan:entry:2035-01-01': 'plan-task'}, []);
    addTearDown(tasks.dispose);
    addTearDown(plans.dispose);
    await _pumpHome(tester, tasks, plans);
    expect(find.text('No active tasks yet'), findsOneWidget);
    await tester.tap(find.text('Plan tasks'));
    await tester.pump();
    expect(find.text('Plan task'), findsOneWidget);
    await tester.tap(find.text('Plan tasks'));
    await tester.pump();
    tasks.tasks.add(_task('new-task', 'New plan task'));
    plans.updateLedger('plan:entry:2035-01-02', 'new-task');
    await tester.pump();
    expect(find.text('New plan task'), findsNothing);
    expect(find.text('No active tasks yet'), findsOneWidget);
  });

  for (final width in [320.0, 900.0]) {
    testWidgets('filter aligns with task cards at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final tasks = _Tasks([_task('regular', 'Regular task')]);
      final plans = _Plans({}, []);
      addTearDown(tasks.dispose);
      addTearDown(plans.dispose);
      await _pumpHome(tester, tasks, plans);

      final filter = find.byKey(const ValueKey('show-plan-tasks-filter'));
      final card = find.byKey(const ValueKey('regular'));
      final filterRect = tester.getRect(filter);
      final cardRect = tester.getRect(card);
      expect(filterRect.left, cardRect.left);
      expect(filterRect.right, lessThan(cardRect.right));
      expect(filterRect.bottom, lessThan(cardRect.top));
      expect(tester.getSize(filter).height, greaterThanOrEqualTo(48));
      expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected,
          isFalse);
      await tester.tap(find.text('Plan tasks'));
      await tester.pump();
      expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected,
          isTrue);
      expect(tester.getSize(filter), filterRect.size);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Plan tasks'));
      await tester.pump();
      expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected,
          isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
