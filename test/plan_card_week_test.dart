import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:twince/screens/plan_screen.dart';
import 'package:twince/services/plan_service.dart';
import 'package:twince/services/week_cycle_service.dart';

class _Plans extends ChangeNotifier implements PlanService {
  _Plans(this.definitions);

  final List<PlanDefinition> definitions;

  @override
  List<PlanDefinition> get plans => definitions;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
      'plan subtitles remain tied to saved weeks when global week changes',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cycle = WeekCycleService(await SharedPreferences.getInstance());
    addTearDown(cycle.dispose);
    await cycle.chooseCurrentWeek(true);
    final anchor = saturdayStartingWeek(DateTime.now());
    final definitions = [
      PlanDefinition(
        id: 'f',
        name: 'F plan',
        university: true,
        anchorMonday: anchor,
        anchorSaturday: anchor,
        anchorOdd: true,
        entries: const [],
      ),
      PlanDefinition(
        id: 'z',
        name: 'Z plan',
        university: true,
        anchorMonday: anchor,
        anchorSaturday: anchor,
        anchorOdd: false,
        entries: const [],
      ),
    ];
    final saved = definitions.map((plan) => plan.toJson()).toList();
    final plans = _Plans(definitions);
    addTearDown(plans.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<WeekCycleService>.value(value: cycle),
        ChangeNotifierProvider<PlanService>.value(value: plans),
      ],
      child: const MaterialApp(home: Scaffold(body: PlanScreen())),
    ));
    await tester.pumpAndSettle();

    void expectPlanLabels() {
      for (final (title, label) in [
        ('F plan', 'F week'),
        ('Z plan', 'Z week')
      ]) {
        final card = find.ancestor(
            of: find.text(title), matching: find.byType(ExpansionTile));
        expect(find.descendant(of: card, matching: find.text(label)),
            findsOneWidget);
      }
      expect(find.text('F week'), findsOneWidget);
      expect(find.text('Z week'), findsOneWidget);
    }

    expect(find.text('Current week: Odd (F)'), findsOneWidget);
    expectPlanLabels();
    await tester.tap(find.byTooltip('Change week'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(WeekParity.even.persianChoiceLabel));
    await tester.pumpAndSettle();
    expect(find.text('Current week: Even (Z)'), findsOneWidget);
    expectPlanLabels();

    await tester.tap(find.text('F plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Z plan'));
    await tester.pumpAndSettle();
    expectPlanLabels();
    expect(find.text('Current week'), findsNothing);
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.byTooltip('Change week'), findsOneWidget);
    expect(definitions.map((plan) => plan.toJson()).toList(), saved);
    expect(tester.takeException(), isNull);
  });
}
