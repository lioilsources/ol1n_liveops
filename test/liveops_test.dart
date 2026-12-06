import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_liveops/ol1n_liveops.dart';

class _NoPlatform implements ReviewPlatform {
  @override
  Future<bool> isAvailable() async => false;
  @override
  Future<void> requestReview() async {}
  @override
  Future<void> openStoreListing({String? appStoreId}) async {}
}

class _Notifier implements LiveOpsNotifier {
  int asked = 0;
  @override
  Future<bool> requestPermission() async {
    asked++;
    return true;
  }

  @override
  Future<void> schedule(
      {required int id,
      required DateTime at,
      required String title,
      required String body,
      required String payload}) async {}

  @override
  Future<void> cancelAll() async {}
}

final calendar = jsonEncode({
  'v': 1,
  'app': 'papanek',
  'drops': [
    {'id': 'cukrovi-2026', 'kind': 'seasonal', 'start': '2026-12-10', 'end': '2026-12-31'}
  ],
});

void main() {
  late List<String> metered;
  late _Notifier notifier;

  setUp(() {
    Ol1nLiveOps.resetForTest();
    metered = [];
    notifier = _Notifier();
  });

  Future<void> init({bool kids = false}) => Ol1nLiveOps.init(
        LiveOpsConfig(
          app: 'papanek',
          appVersion: '1.0.0',
          store: MemoryLiveOpsStore(),
          kids: kids,
          meter: (e, p) => metered.add('$e $p'),
          bundledCalendar: calendar,
          notifier: notifier,
        ),
        clock: () => DateTime(2026, 12, 12, 9),
        platform: _NoPlatform(),
        observeLifecycle: false,
      );

  test('before init everything is a no-op', () {
    Ol1nLiveOps.coreAction('recipe_cooked');
    Ol1nLiveOps.paywallView();
    expect(Ol1nLiveOps.isReady, isFalse);
    expect(Ol1nLiveOps.review.happyMoment('x'), ReviewVerdict.fewActiveDays);
    expect(Ol1nLiveOps.handleLink(Uri.parse('https://olin.now/papanek/d/x')), isNull);
  });

  test('core action, paywall and links are measured', () async {
    await init();
    Ol1nLiveOps.coreAction('recipe_cooked');
    Ol1nLiveOps.paywallView();
    expect(
        Ol1nLiveOps.handleLink(Uri.parse('https://olin.now/papanek/d/cukrovi-2026'),
            via: 'cpp'),
        'cukrovi-2026');
    expect(Ol1nLiveOps.handleLink(Uri.parse('https://olin.now/papanek/d/unknown')),
        isNull);
    await Future<void>.delayed(Duration.zero);
    expect(metered.where((m) => !m.startsWith('notif_')), [
      'core_action {action: recipe_cooked}',
      'paywall_view {}',
      'drop_seen {drop: cukrovi-2026}',
      'drop_open {drop: cukrovi-2026, via: cpp}',
    ]);
  });

  test('notification permission: after the first core action, once', () async {
    await init();
    Ol1nLiveOps.coreAction('recipe_cooked');
    await Future<void>.delayed(Duration.zero);
    Ol1nLiveOps.coreAction('recipe_cooked');
    await Future<void>.delayed(Duration.zero);
    expect(notifier.asked, 1);
    expect(metered.where((m) => m.startsWith('notif_optin')).single,
        'notif_optin {result: granted}');
  });

  test('a kids app measures nothing and asks no permission', () async {
    await init(kids: true);
    Ol1nLiveOps.coreAction('recipe_cooked');
    Ol1nLiveOps.paywallView();
    Ol1nLiveOps.handleLink(Uri.parse('https://olin.now/papanek/d/cukrovi-2026'));
    await Future<void>.delayed(Duration.zero);
    expect(metered, isEmpty);
    expect(notifier.asked, 0);
    expect(Ol1nLiveOps.isKids, isTrue);
  });
}
