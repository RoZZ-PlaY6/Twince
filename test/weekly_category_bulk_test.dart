import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:provider/provider.dart';
import 'package:twince/screens/weekly_tasks_screen.dart';
import 'package:twince/services/weekly_task_service.dart';

class _Store extends ChangeNotifier implements WeeklyTaskService {
  _Store(this.tasks, this.categories);
  final List<WeeklyTask> tasks;
  final List<WeeklyCategory> categories;

  @override
  List<WeeklyTask> getAll() => List.of(tasks);
  @override
  List<WeeklyCategory> getCategories() => categories;
  @override
  String categoryName(String? id) =>
      categories
          .where((category) => category.id == id)
          .map((category) => category.name)
          .firstOrNull ??
      uncategorizedWeeklyLabel;
  @override
  Future<void> save(WeeklyTask task) async {
    tasks[tasks.indexWhere((item) => item.id == task.id)] = task;
    notifyListeners();
  }

  @override
  Future<void> delete(String id) async {
    tasks.removeWhere((task) => task.id == id);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('global actions still apply across categories', (tester) async {
    final week = weeklyKey(DateTime.now());
    final store = _Store([
      WeeklyTask(
          id: 'one',
          title: 'One',
          targetPerWeek: 3,
          doneThisWeek: 2,
          weekKey: week,
          categoryId: 'a'),
      WeeklyTask(
          id: 'two',
          title: 'Two',
          targetPerWeek: 3,
          doneThisWeek: 1,
          weekKey: week,
          categoryId: 'b'),
    ], [
      WeeklyCategory(id: 'a', name: 'Alpha'),
      WeeklyCategory(id: 'b', name: 'Beta')
    ]);
    addTearDown(store.dispose);
    await tester.pumpWidget(ChangeNotifierProvider<WeeklyTaskService>.value(
      value: store,
      child: const MaterialApp(home: Scaffold(body: WeeklyTasksScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset all').last);
    await tester.pumpAndSettle();
    expect(store.tasks.every((task) => task.doneThisWeek == 0), isTrue);
    await tester.tap(find.text('Delete all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all').last);
    await tester.pumpAndSettle();
    expect(store.tasks, isEmpty);
    expect(store.categories, hasLength(2));
  });

  test('week exclusion survives reload and preserves history and later weeks',
      () async {
    final directory = await Directory.systemTemp.createTemp('weekly_category_');
    Hive.init(directory.path);
    var service = await WeeklyTaskService.initialize();
    final current = saturdayOf(DateTime.now());
    final week = weeklyKey(current);
    final previous = weeklyKey(current.subtract(const Duration(days: 7)));
    final next = DateTime(current.year, current.month, current.day + 7);
    try {
      await service.save(WeeklyTask(
          id: 'saved',
          title: 'Saved',
          targetPerWeek: 5,
          doneThisWeek: 3,
          weekKey: week,
          categoryId: 'a',
          history: {previous: const WeeklyResult(2, 5)},
          excludedWeeks: {week}));
      service.dispose();
      await Hive.box<String>('weekly_tasks').close();
      final box = await Hive.openBox<String>('weekly_tasks');
      final restored = WeeklyTask.fromJson(
          jsonDecode(box.get('saved')!) as Map<String, dynamic>);
      expect(restored.excludedWeeks, {week});
      expect(restored.resultFor(previous).done, 2);
      expect(restored.resultFor(week).target, 0);
      service = await WeeklyTaskService.initialize();
      await service.reconcileWeek(now: next);
      final rolled = service.getAll().single;
      expect(rolled.weekKey, weeklyKey(next));
      expect(rolled.resultFor(previous).done, 2);
      expect(rolled.resultFor(week).target, 0);
      expect(rolled.resultFor(weeklyKey(next)).target, 5);
    } finally {
      service.dispose();
      await Hive.close();
      await directory.delete(recursive: true);
    }
  });
  for (final width in [320.0, 900.0]) {
    testWidgets('category actions isolate the displayed week at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final week = weeklyKey(DateTime.now());
      final previous = weeklyKey(
          saturdayOf(DateTime.now()).subtract(const Duration(days: 7)));
      final store = _Store([
        WeeklyTask(
            id: 'one',
            title: 'One',
            targetPerWeek: 5,
            doneThisWeek: 3,
            weekKey: week,
            categoryId: 'a',
            history: {previous: const WeeklyResult(2, 5)}),
        WeeklyTask(
            id: 'two',
            title: 'Two',
            targetPerWeek: 5,
            doneThisWeek: 4,
            weekKey: week,
            categoryId: 'b'),
        WeeklyTask(
            id: 'other-week',
            title: 'Other week',
            targetPerWeek: 5,
            doneThisWeek: 1,
            weekKey: previous,
            categoryId: 'a'),
        WeeklyTask(
            id: 'none',
            title: 'None',
            targetPerWeek: 5,
            doneThisWeek: 2,
            weekKey: week),
      ], [
        WeeklyCategory(id: 'a', name: 'Alpha'),
        WeeklyCategory(id: 'b', name: 'Beta')
      ]);
      addTearDown(store.dispose);
      await tester.pumpWidget(ChangeNotifierProvider<WeeklyTaskService>.value(
        value: store,
        child: const MaterialApp(home: Scaffold(body: WeeklyTasksScreen())),
      ));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Actions for Alpha'), findsNothing);
      expect(find.text('Actions'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Alpha'));
      await tester.pumpAndSettle();
      expect(find.text('Actions'), findsOneWidget);
      await tester.tap(find.text('Actions'));
      await tester.pumpAndSettle();
      expect(find.text('Reset task progress'), findsOneWidget);
      expect(find.text('Delete tasks in this category'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      Future<void> openAction(String label) async {
        await tester.tap(find.text('Actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await openAction('Reset task progress');
      expect(find.textContaining('1 tasks in "Alpha" for the week of $week'),
          findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.tasks.first.doneThisWeek, 3);
      await openAction('Reset task progress');
      await tester.tap(find.text('Reset progress'));
      await tester.pumpAndSettle();
      expect(store.tasks.first.doneThisWeek, 0);
      expect(store.tasks[1].doneThisWeek, 4);
      expect(store.tasks[2].doneThisWeek, 1);
      expect(store.tasks[3].doneThisWeek, 2);
      await openAction('Delete tasks in this category');
      expect(find.textContaining('The category itself will remain'),
          findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.tasks.first.excludedWeeks, isEmpty);
      await openAction('Delete tasks in this category');
      await tester.tap(find.text('Delete tasks'));
      await tester.pumpAndSettle();
      expect(store.tasks.first.excludedWeeks, {week});
      expect(store.tasks.first.resultFor(previous).done, 2);
      expect(store.tasks.first.resultFor(week).target, 0);
      expect(store.categories.map((category) => category.id), contains('a'));
      expect(find.text('One'), findsNothing);
      expect(find.text('No tasks in this category'), findsOneWidget);
      final restored = WeeklyTask.fromJson(
          jsonDecode(jsonEncode(store.tasks.first.toJson()))
              as Map<String, dynamic>);
      expect(restored.excludedWeeks, {week});
      expect(restored.resultFor(previous).done, 2);
      expect(restored.resultFor(week).target, 0);
      await tester.tap(find.text('Actions'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<PopupMenuItem<String>>(find.ancestor(
                  of: find.text('Reset task progress'),
                  matching: find.byType(PopupMenuItem<String>)))
              .enabled,
          isFalse);
      expect(
          tester
              .widget<PopupMenuItem<String>>(find.ancestor(
                  of: find.text('Delete tasks in this category'),
                  matching: find.byType(PopupMenuItem<String>)))
              .enabled,
          isFalse);
      expect(find.text('Delete category'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
