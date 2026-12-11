import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_liveops/ol1n_liveops.dart';

class FakePlatform implements ReviewPlatform {
  bool available = true;
  int requests = 0;
  int listings = 0;
  String? listingId;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> requestReview() async => requests++;

  @override
  Future<void> openStoreListing({String? appStoreId}) async {
    listings++;
    listingId = appStoreId;
  }
}

const rules = ReviewRules();

ReviewState state({
  int today = 100,
  int installDay = 90,
  int activeDays = 5,
  int coreActions = 10,
  int versionDays = 3,
  Duration session = const Duration(minutes: 5),
  int? negative,
  List<int> requests = const [],
  Duration? paywall,
}) =>
    ReviewState(
      today: today,
      installDay: installDay,
      activeDays: activeDays,
      coreActions: coreActions,
      activeDaysOnVersion: versionDays,
      sessionLength: session,
      lastNegativeDay: negative,
      requestDays: requests,
      paywallClosedAgo: paywall,
    );

void main() {
  group('rules', () {
    test('a seasoned, happy user may be asked', () {
      expect(decideReview(rules, state()), ReviewVerdict.ok);
    });

    test('every threshold, at its edge', () {
      ReviewVerdict v(ReviewState s) => decideReview(rules, s);
      expect(v(state(activeDays: 2)), ReviewVerdict.fewActiveDays);
      expect(v(state(activeDays: 3)), ReviewVerdict.ok);
      expect(v(state(coreActions: 4)), ReviewVerdict.fewCoreActions);
      expect(v(state(coreActions: 5)), ReviewVerdict.ok);
      expect(v(state(installDay: 99)), ReviewVerdict.tooSoonAfterInstall);
      expect(v(state(installDay: 98)), ReviewVerdict.ok);
      expect(v(state(session: const Duration(seconds: 59))),
          ReviewVerdict.shortSession);
      expect(v(state(session: const Duration(seconds: 60))), ReviewVerdict.ok);
      expect(v(state(negative: 87)), ReviewVerdict.recentNegative);
      expect(v(state(negative: 86)), ReviewVerdict.ok);
      expect(v(state(requests: [-19])), ReviewVerdict.recentRequest);
      expect(v(state(requests: [-20])), ReviewVerdict.ok);
      expect(v(state(versionDays: 1)), ReviewVerdict.freshUpdate);
      expect(v(state(versionDays: 2)), ReviewVerdict.ok);
      expect(v(state(paywall: const Duration(minutes: 9))),
          ReviewVerdict.afterPaywall);
      expect(v(state(paywall: const Duration(minutes: 10))), ReviewVerdict.ok);
    });

    test('at most 3 requests in 365 days', () {
      // 120 days apart is fine, but a 4th within a year is not.
      expect(decideReview(rules, state(today: 400, requests: [40, 160, 280])),
          ReviewVerdict.yearlyLimit);
      expect(decideReview(rules, state(today: 405, requests: [40, 160, 280])),
          ReviewVerdict.ok);
    });

    test('kids: only from the parent zone', () {
      expect(decideReview(rules, state(), kids: true),
          ReviewVerdict.kidsOutsideParentZone);
      expect(decideReview(rules, state(), kids: true, parentZone: true),
          ReviewVerdict.ok);
    });

    test('the app may change only the core action threshold', () {
      expect(
          decideReview(const ReviewRules(minCoreActions: 20), state()),
          ReviewVerdict.fewCoreActions);
    });
  });

  group('controller', () {
    late DateTime clock;
    late MemoryLiveOpsStore store;
    late FakePlatform platform;
    late List<String> metered;

    setUp(() {
      clock = DateTime(2026, 12, 1, 12);
      store = MemoryLiveOpsStore();
      platform = FakePlatform();
      metered = [];
    });

    // Let a pending request of the previous test fire before the next one.
    tearDown(() => Future<void>.delayed(const Duration(milliseconds: 30)));

    Future<LiveOpsReview> launch({String version = '1.0.0', bool kids = false}) async {
      final r = LiveOpsReview(
        store: store,
        appVersion: version,
        appStoreId: '123',
        kids: kids,
        platform: platform,
        meter: (e, p) => metered.add('$e $p'),
        delay: const Duration(milliseconds: 10),
        clock: () => clock,
      );
      await r.init(observeLifecycle: false);
      await r.idle;
      return r;
    }

    Future<LiveOpsReview> seasoned() async {
      LiveOpsReview r = await launch();
      for (var day = 0; day < 3; day++) {
        await r.idle;
        clock = clock.add(const Duration(days: 1));
        r = await launch();
      }
      for (var i = 0; i < 5; i++) {
        r.recordCoreAction();
      }
      clock = clock.add(const Duration(minutes: 2));
      await r.idle;
      return r;
    }

    test('a fresh install is never asked', () async {
      final r = await launch();
      expect(r.happyMoment('photo_saved'), ReviewVerdict.fewActiveDays);
    });

    test('after 4 active days, 5 core actions and 2 minutes: asked once',
        () async {
      final r = await seasoned();
      expect(r.happyMoment('photo_saved'), ReviewVerdict.ok);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(platform.requests, 1);
      expect(metered, ['review_requested {moment: photo_saved}']);
      await r.idle;
      expect(r.happyMoment('photo_saved'), ReviewVerdict.recentRequest);
      expect(store.values[LiveOpsReview.kRequests], '${liveOpsDay(clock)}');
    });

    test('going to the background cancels a pending request', () async {
      final r = await seasoned();
      expect(r.happyMoment('photo_saved'), ReviewVerdict.ok);
      r.appPaused();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(platform.requests, 0);
    });

    test('a negative signal blocks for 14 days and cancels a pending one',
        () async {
      var r = await seasoned();
      expect(r.happyMoment('photo_saved'), ReviewVerdict.ok);
      r.negativeSignal('thumb_down');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(platform.requests, 0);
      expect(r.happyMoment('photo_saved'), ReviewVerdict.recentNegative);
      await r.idle;
      clock = clock.add(const Duration(days: 14));
      r = await launch();
      clock = clock.add(const Duration(minutes: 2));
      expect(r.happyMoment('photo_saved'), ReviewVerdict.ok);
    });

    test('an update waits for the second active day on the new version',
        () async {
      var r = await seasoned();
      await r.idle;
      r = await launch(version: '1.1.0');
      clock = clock.add(const Duration(minutes: 2));
      expect(r.happyMoment('photo_saved'), ReviewVerdict.freshUpdate);
      await r.idle;
      clock = clock.add(const Duration(days: 1));
      r = await launch(version: '1.1.0');
      clock = clock.add(const Duration(minutes: 2));
      expect(r.happyMoment('photo_saved'), ReviewVerdict.ok);
    });

    test('the session counts foreground time only', () async {
      final r = await seasoned();
      r.appPaused();
      clock = clock.add(const Duration(minutes: 10));
      r.appResumed();
      expect(r.verdict(), ReviewVerdict.ok); // 2 min before the pause count
      r.appPaused();
      clock = clock.add(const Duration(hours: 1));
      r.appResumed(); // a new session
      expect(r.verdict(), ReviewVerdict.shortSession);
    });

    test('no dialog when the platform has none', () async {
      platform.available = false;
      final r = await seasoned();
      r.happyMoment('photo_saved');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(platform.requests, 0);
      expect(metered, isEmpty);
    });

    test('the settings row opens the store page, never the dialog', () async {
      final r = await launch();
      await r.openStorePage();
      expect(platform.listings, 1);
      expect(platform.listingId, '123');
      expect(platform.requests, 0);
      expect(metered.single, 'store_review_link {}');
    });

    test('a broken store means defaults, not a crash', () async {
      final r = LiveOpsReview(
        store: _BrokenStore(),
        appVersion: '1.0.0',
        platform: platform,
        clock: () => clock,
      );
      await r.init(observeLifecycle: false);
      expect(r.happyMoment('x'), ReviewVerdict.fewActiveDays);
    });
  });
}

class _BrokenStore implements LiveOpsStore {
  @override
  Future<String?> read(String key) => Future.error(StateError('disk'));
  @override
  Future<void> write(String key, String value) =>
      Future.error(StateError('disk'));
  @override
  Future<void> remove(String key) => Future.error(StateError('disk'));
}
