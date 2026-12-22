import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:twince/screens/settings_screen.dart';
import 'package:twince/services/user_preferences_service.dart';
import 'package:twince/models/task.dart';
import 'package:twince/screens/home_screen.dart';
import 'package:twince/screens/reminder_screen.dart';
import 'package:twince/services/storage_service.dart';
import 'package:twince/services/calendar_event_service.dart';
import 'package:twince/theme/app_theme.dart';
import 'package:twince/theme/twince_theme.dart';

class _TaskStore extends ChangeNotifier implements StorageService {
  @override
  List<Task> getAllTasks() => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Events extends ChangeNotifier implements CalendarEventService {
  _Events([this.items = const []]);
  final List<CalendarEvent> items;
  @override
  List<CalendarEvent> get events => items;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Settings theme selects the create modal palette', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await UserPreferencesService.instance.init();
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _Events();
    addTearDown(store.dispose);
    for (final theme in ['christmas', 'midnight', 'christmas']) {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));
      await tester.pumpAndSettle();
      final option = find.byKey(ValueKey('theme-option-$theme'));
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
      await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
        value: store,
        child: MaterialApp(
          theme: UserPreferencesService.instance.appTheme.themeData,
          home: const Scaffold(body: ReminderScreen()),
        ),
      ));
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add Event'));
      await tester.pumpAndSettle();
      final panel = tester.widget<Container>(find.byKey(const ValueKey('add-event-panel')));
      final gradient = (panel.decoration! as BoxDecoration).gradient! as LinearGradient;
      final expectedFill = theme == 'midnight' ? const Color(0xFF121F3B) : const Color(0xFF281D4D);
      expect(gradient.colors.first, theme == 'midnight' ? const Color(0xFF0C142B) : const Color(0xFF120F32));
      final title = tester.widget<TextField>(find.descendant(
          of: find.widgetWithText(TextFormField, 'Event title'),
          matching: find.byType(TextField)));
      expect(title.decoration!.fillColor, expectedFill);
      await tester.tap(find.text('Event time'));
      await tester.pumpAndSettle();
      expect(find.text('Select time'), findsOneWidget);
      await tester.ensureVisible(find.text('None'));
      await tester.tap(find.text('None'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom before event').last);
      await tester.pumpAndSettle();
      final amount = tester.widget<TextField>(find.descendant(
          of: find.widgetWithText(TextFormField, 'Before event'),
          matching: find.byType(TextField)));
      expect(amount.decoration!.fillColor, expectedFill);
      await tester.ensureVisible(find.text('Save event'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    await UserPreferencesService.instance.saveAppTheme(TwinceThemeId.midnight);
  });

  testWidgets('annual events mark and appear on the following year',
      (tester) async {
    tester.view.physicalSize = const Size(480, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final store = _Events([
      CalendarEvent(id: 'annual', notificationId: -1, title: 'Birthday',
          date: DateTime(now.year, now.month, 5), repeatYearly: true),
    ]);
    addTearDown(store.dispose);
    await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
      value: store,
      child: const MaterialApp(home: Scaffold(body: ReminderScreen())),
    ));
    for (var index = 0; index < 12; index++) {
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
    }
    final date = DateTime(now.year + 1, now.month, 5);
    final day = DateFormat('yyyy-MM-dd').format(date);
    expect(find.byKey(ValueKey('calendar-marker-$day')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('calendar-day-$day')));
    await tester.pumpAndSettle();
    expect(find.text('Birthday'), findsOneWidget);
  });

  testWidgets('create panel fits narrow and wide layouts with expanded options',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final store = _Events();
    addTearDown(store.dispose);
    for (final width in [320.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 700);
      await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
        value: store,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: ReminderScreen()),
        ),
      ));
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add Event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Event time'));
      await tester.pumpAndSettle();
      expect(find.text('Select time'), findsOneWidget);
      await tester.ensureVisible(find.text('None'));
      await tester.tap(find.text('None'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom before event').last);
      await tester.pumpAndSettle();
      expect(find.text('Before event'), findsWidgets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save event'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Save event')).bottom, lessThanOrEqualTo(450));
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('reminder picker fits and returns typed time at both widths',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _Events();
    addTearDown(store.dispose);

    for (final width in [420.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 1000);
      await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
        value: store,
        child: MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
            child: child!,
          ),
          home: const Scaffold(body: ReminderScreen()),
        ),
      ));
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add Event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Event time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select time'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Switch to text input mode'), findsOneWidget);
      expect(find.text('AM'), findsWidgets);
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
          of: find.byType(TimePickerDialog), matching: find.byType(TextField));
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.first, '09');
      await tester.enterText(fields.last, '05');
      await tester.tap(find.text('AM').last);
      await tester.tap(find.descendant(
          of: find.byType(TimePickerDialog),
          matching: find.byIcon(Icons.access_time)));
      await tester.pumpAndSettle();
      final dialog = tester.getRect(find.byType(TimePickerDialog));
      for (final digits in ['9', '05']) {
        final text = find.descendant(
            of: find.byType(TimePickerDialog), matching: find.text(digits));
        expect(text, findsOneWidget);
        expect(dialog.contains(tester.getRect(text).topLeft), isTrue);
        expect(dialog.contains(tester.getRect(text).bottomRight), isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('9:05 AM'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('floating add event uses the selected day and stays visible',
      (tester) async {
    tester.view.physicalSize = const Size(480, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final date = DateTime(now.year, now.month, 10);
    final store = _Events(List.generate(
        12,
        (index) => CalendarEvent(
            id: '$index',
            notificationId: -index - 1,
            title: 'Event $index',
            date: date)));
    addTearDown(store.dispose);
    await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
      value: store,
      child: const MaterialApp(home: Scaffold(body: ReminderScreen())),
    ));
    final day = DateFormat('yyyy-MM-dd').format(date);
    await tester.tap(find.byKey(ValueKey('calendar-day-$day')));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FloatingActionButton, 'Add Event');
    expect(button, findsOneWidget);
    final buttonPosition = tester.getTopLeft(button);
    await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(button), buttonPosition);
    expect(tester.getBottomLeft(find.text('Event 11')).dy,
        lessThan(tester.getTopLeft(button).dy));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Add Event'), findsNWidgets(2));
    expect(find.text('Date: ${DateFormat.yMMMd().format(date)}'), findsOneWidget);
  });

  testWidgets('calendar stays compact at phone and desktop widths',
      (tester) async {
    final store = _Events();
    addTearDown(store.dispose);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    for (final width in [320.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
        value: store,
        child: const MaterialApp(home: Scaffold(body: ReminderScreen())),
      ));
      await tester.pumpAndSettle();
      final now = DateTime.now();
      var month = DateTime(now.year, now.month);
      while ((DateTime(month.year, month.month).weekday % 7 +
                  DateUtils.getDaysInMonth(month.year, month.month) + 6) ~/
              7 !=
          6) {
        await tester.tap(find.byTooltip('Next month'));
        await tester.pumpAndSettle();
        month = DateTime(month.year, month.month + 1);
      }
      final grid = find.byType(GridView);
      expect(tester.getSize(grid).width, lessThanOrEqualTo(476));
      expect(tester.getSize(grid).height, 6 * 44.0);
      final lastDay = DateUtils.getDaysInMonth(month.year, month.month);
      expect(
          find.byKey(ValueKey(
              'calendar-day-${month.year}-${month.month.toString().padLeft(2, '0')}-$lastDay')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
      'calendar marks event dates and lists the selected day in time order',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final firstDate = DateTime(now.year, now.month, 10);
    final secondDate = DateTime(now.year, now.month, 11);
    final store = _Events([
      CalendarEvent(
          id: 'a',
          notificationId: -1,
          title: 'Later',
          date: firstDate,
          hour: 11,
          minute: 0),
      CalendarEvent(
          id: 'b',
          notificationId: -2,
          title: 'Earlier',
          date: firstDate,
          hour: 9,
          minute: 0),
      CalendarEvent(
          id: 'c', notificationId: -3, title: 'Other day', date: secondDate),
    ]);
    addTearDown(store.dispose);
    await tester.pumpWidget(ChangeNotifierProvider<CalendarEventService>.value(
      value: store,
      child: const MaterialApp(home: Scaffold(body: ReminderScreen())),
    ));
    final prefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    expect(find.byKey(ValueKey('calendar-marker-$prefix-10')), findsOneWidget);
    expect(find.byKey(ValueKey('calendar-marker-$prefix-11')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('calendar-day-$prefix-10')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Earlier'), 200,
        scrollable: find.descendant(
            of: find.byType(ReminderScreen),
            matching: find.byType(Scrollable)).first);
    expect(tester.getTopLeft(find.text('Earlier')).dy,
        lessThan(tester.getTopLeft(find.text('Later')).dy));
    expect(find.text('Other day'), findsNothing);
  });

  testWidgets('Reminder tab opens a calendar with date and month selection',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _TaskStore();
    final events = _Events();
    addTearDown(store.dispose);
    addTearDown(events.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<StorageService>.value(value: store),
        ChangeNotifierProvider<CalendarEventService>.value(value: events),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const HomeScreen(),
      ),
    ));
    await tester.pump();
    expect(tester.getCenter(find.text('Plan')).dx,
        lessThan(tester.getCenter(find.text('Reminder')).dx));
    await tester.tap(find.text('Reminder'));
    await tester.pumpAndSettle();
    expect(find.byType(ReminderScreen), findsOneWidget);
    final now = DateTime.now();
    expect(
        find.byKey(ValueKey(
            'calendar-day-${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').last);
    await tester.pumpAndSettle();
    final nextMonth = DateTime(now.year, now.month + 1);
    expect(
        find.byKey(ValueKey(
            'calendar-day-${nextMonth.year}-${nextMonth.month.toString().padLeft(2, '0')}-15')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(find.byType(ReminderScreen), findsNothing);
  });
}
