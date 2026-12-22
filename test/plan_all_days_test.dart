import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:twince/models/task.dart';
import 'package:twince/screens/plan_screen.dart';
import 'package:twince/services/plan_service.dart';
import 'package:twince/services/storage_service.dart';
import 'package:twince/theme/app_theme.dart';

class _Tasks extends ChangeNotifier implements StorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Plans extends ChangeNotifier implements PlanService {
  final saved = <PlanDefinition>[];

  @override
  Future<void> save(PlanDefinition plan) async {
    saved.add(plan);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _openEditor(
    WidgetTester tester, _Tasks tasks, _Plans plans) async {
  await tester.binding.setSurfaceSize(const Size(800, 1000));
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<StorageService>.value(value: tasks),
      ChangeNotifierProvider<PlanService>.value(value: plans),
    ],
    child: MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                    onPressed: () => showAddPlanFlow(context),
                    child: const Text('Open plans'),
                  ))),
    ),
  ));
  await tester.tap(find.text('Open plans'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('University'));
  await tester.pumpAndSettle();
}

Future<void> _chooseDay(WidgetTester tester, String label) async {
  await tester.tap(find.text('Add task to day'));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(DropdownButtonFormField<int>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _addTask(WidgetTester tester, String title) async {
  await tester.tap(find.text('Next: task details'));
  await _pumpTaskForm(tester);
  await tester.enterText(
      find.widgetWithText(TextFormField, 'Task Title'), title);
  await tester.tap(find.text('Daily').last);
  await tester.ensureVisible(find.text('Add to plan'));
  await tester.tap(find.text('Add to plan'));
  await tester.pumpAndSettle();
}

Future<void> _pumpTaskForm(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void _ignoreExistingInkAssertion() {
  final originalHandler = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.toString().contains(
        'ListTile background color or ink splashes may be invisible')) {
      return;
    }
    originalHandler?.call(details);
  };
  addTearDown(() => FlutterError.onError = originalHandler);
}

void main() {
  testWidgets('all days and single day save independent entries',
      (tester) async {
    final tasks = _Tasks();
    final plans = _Plans();
    addTearDown(tasks.dispose);
    addTearDown(plans.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _openEditor(tester, tasks, plans);
    _ignoreExistingInkAssertion();

    await _chooseDay(tester, 'All days');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find
        .byWidgetPredicate((widget) =>
            widget is DropdownMenuItem<String> && widget.value == 'even')
        .last);
    await tester.pumpAndSettle();
    await _addTask(tester, 'Everyday task');
    expect(find.text('Everyday task'), findsWidgets);
    expect(plans.saved, isEmpty);

    await _chooseDay(tester, 'Monday');
    await _addTask(tester, 'Monday task');
    expect(find.text('Monday task'), findsOneWidget);
    await tester.tap(find.text('Create plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Z').last);
    await tester.pumpAndSettle();

    final plan = plans.saved.single;
    final daily =
        plan.entries.where((entry) => entry.title == 'Everyday task').toList();
    expect(daily.map((entry) => entry.weekday).toSet(), {1, 2, 3, 4, 5, 6, 7});
    expect(daily.map((entry) => entry.id).toSet(), hasLength(7));
    expect(daily.every((entry) => entry.weeks == 'even'), isTrue);
    expect(
        daily.every((entry) =>
            entry.taskOptions['category'] == TaskCategory.daily.name),
        isTrue);
    expect(
        plan.entries
            .where((entry) => entry.title == 'Monday task')
            .single
            .weekday,
        1);
  });

  testWidgets('canceling either step creates no entries', (tester) async {
    final tasks = _Tasks();
    final plans = _Plans();
    addTearDown(tasks.dispose);
    addTearDown(plans.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _openEditor(tester, tasks, plans);
    _ignoreExistingInkAssertion();
    await _chooseDay(tester, 'All days');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Add tasks to weekdays.'), findsOneWidget);
    await _chooseDay(tester, 'All days');
    await tester.tap(find.text('Next: task details'));
    await _pumpTaskForm(tester);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Task Title'), 'Canceled task');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Add tasks to weekdays.'), findsOneWidget);
    expect(plans.saved, isEmpty);
  });
}
