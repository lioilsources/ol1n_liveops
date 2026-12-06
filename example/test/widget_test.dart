import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_liveops/ol1n_liveops.dart';
import 'package:ol1n_liveops_example/main.dart';

void main() {
  testWidgets('drops, the main action and the settings rows', (tester) async {
    final events = <String>[];
    await tester.runAsync(() async {
      await Ol1nLiveOps.init(
        LiveOpsConfig(
          app: 'example',
          appVersion: kAppVersion,
          store: MemoryLiveOpsStore(),
          bundledCalendar: await rootBundle.loadString('assets/liveops.json'),
          meter: (e, p) => events.add(e),
        ),
        clock: () => DateTime(2026, 12, 6, 12),
        observeLifecycle: false,
      );
    });
    await tester.pumpWidget(const ExampleApp());
    expect(find.text('Advent'), findsOneWidget);
    expect(find.text('Easter'), findsNothing); // preview starts 1. 3. 2027
    expect(find.text('New'), findsOneWidget);

    await tester.tap(find.text('Advent'));
    await tester.pump();
    expect(find.text('New'), findsNothing);

    await tester.tap(find.text('Do the main thing'));
    await tester.pump();
    expect(find.text('review: fewActiveDays'), findsOneWidget);

    expect(find.text('Rate the app'), findsOneWidget);
    expect(find.text('Anonymous statistics'), findsOneWidget);
    expect(events, ['drop_seen', 'drop_open', 'core_action']);
  });
}
