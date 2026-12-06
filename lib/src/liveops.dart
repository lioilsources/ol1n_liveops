import 'dart:async';

import 'drops.dart';
import 'notifications.dart';
import 'review.dart';
import 'review_rules.dart';
import 'store.dart';

/// One app's LiveOps setup.
class LiveOpsConfig {
  const LiveOpsConfig({
    required this.app,
    required this.appVersion,
    required this.store,
    this.appStoreId,
    this.kids = false,
    this.coreActionThreshold = 5,
    this.meter,
    this.bundledCalendar,
    this.notifier,
  });

  /// The app id (`apps.yaml` in StoreMetrics), also the deep link slug.
  final String app;

  /// A constant checked against `pubspec.yaml` (as in `ol1n_telemetry`).
  final String appVersion;
  final LiveOpsStore store;

  /// Numeric App Store id, for the store page on iOS.
  final String? appStoreId;

  /// `kids: true` in `apps.yaml`: no measuring through the package, review
  /// prompt and store links only from the parent zone.
  final bool kids;

  /// Core actions before the review prompt may appear (default 5).
  final int coreActionThreshold;

  /// `Telemetry.track` when the app's dictionary includes
  /// `TelemetryDictionary.liveOps(...)`. Ignored in a kids app.
  final LiveOpsMeter? meter;

  /// The calendar bundled with this release (`assets/liveops.json`);
  /// null for an app without drops yet.
  final String? bundledCalendar;

  /// Local notifications; null for none.
  final LiveOpsNotifier? notifier;
}

/// LiveOps for ol1n apps (LIVEOPS plan §7–§9). Static, like `Telemetry`:
///
/// ```dart
/// await Ol1nLiveOps.init(LiveOpsConfig(
///   app: 'papanek',
///   appVersion: kAppVersion,
///   appStoreId: '…',
///   store: liveOpsStore,
///   meter: Telemetry.track,
///   bundledCalendar: await rootBundle.loadString('assets/liveops.json'),
/// ));
/// Ol1nLiveOps.coreAction('recipe_cooked');
/// Ol1nLiveOps.review.happyMoment('recipe_cooked');
/// ```
abstract final class Ol1nLiveOps {
  static LiveOpsConfig? _config;
  static LiveOpsReview? _review;
  static LiveOpsDrops? _drops;
  static LiveOpsNotifications? _notifications;
  static int _coreActions = 0;

  static bool get isReady => _review != null;
  static bool get isKids => _config?.kids ?? false;

  static LiveOpsReview get review => _review ?? _idleReview;
  static LiveOpsDrops get drops => _drops ?? _idleDrops;
  static LiveOpsNotifications get notifications =>
      _notifications ?? _idleNotifications;

  static Future<void> init(
    LiveOpsConfig config, {
    DateTime Function()? clock,
    ReviewPlatform? platform,
    Duration reviewDelay = const Duration(milliseconds: 1500),
    bool observeLifecycle = true,
  }) async {
    if (_config != null) return;
    _config = config;
    final meter = config.kids ? null : config.meter;
    final r = LiveOpsReview(
      store: config.store,
      appVersion: config.appVersion,
      appStoreId: config.appStoreId,
      kids: config.kids,
      rules: ReviewRules(minCoreActions: config.coreActionThreshold),
      platform: platform ?? const InAppReviewPlatform(),
      meter: meter,
      delay: reviewDelay,
      clock: clock,
    );
    await r.init(observeLifecycle: observeLifecycle);
    final bundled = config.bundledCalendar;
    final d = LiveOpsDrops(
      store: config.store,
      calendar: (bundled == null
              ? null
              : DropCalendar.parse(config.app, bundled)) ??
          DropCalendar(config.app, const []),
      appVersion: config.appVersion,
      meter: meter,
      clock: clock,
    );
    await d.init();
    _notifications = LiveOpsNotifications(
      store: config.store,
      notifier: config.notifier,
      meter: meter,
      clock: clock,
    );
    try {
      _coreActions =
          int.tryParse(await config.store.read(LiveOpsReview.kCoreActions) ??
                  '') ??
              0;
    } catch (_) {}
    _review = r;
    _drops = d;
  }

  /// The app's main action happened (plan §9 table: `photo_saved`,
  /// `run_finished`, …). Feeds the review rules, the notification opt-in
  /// moment and `core_action` in telemetry.
  static void coreAction(String action) {
    final c = _config;
    if (c == null) return;
    _review?.recordCoreAction();
    _coreActions++;
    if (!c.kids) c.meter?.call('core_action', {'action': action});
    if (_coreActions == 1 && !c.kids && c.notifier != null) {
      unawaited(notifications.askPermission(coreActions: _coreActions));
    }
  }

  /// The purchase screen was shown.
  static void paywallView() {
    final c = _config;
    if (c == null || c.kids) return;
    c.meter?.call('paywall_view', const {});
  }

  /// The purchase screen was closed without buying: no review prompt now.
  static void paywallClosed() => _review?.paywallClosed();

  /// A deep link `https://olin.now/<app>/d/<drop>` arrived. Returns the drop
  /// id when it is one of ours and in the calendar, and counts it as opened
  /// from [via] (`web` by default; `apple_event`, `cpp` when the app knows).
  static String? handleLink(Uri uri, {String via = 'web'}) {
    final c = _config;
    final d = _drops;
    if (c == null || d == null) return null;
    final id = parseDropLink(uri, c.app);
    if (id == null || d.calendar.byId(id) == null) return null;
    d.opened(id, via);
    return id;
  }

  /// Tests only.
  static void resetForTest() {
    _review?.dispose();
    _config = null;
    _review = null;
    _drops = null;
    _notifications = null;
    _coreActions = 0;
  }

  static final _idleStore = MemoryLiveOpsStore();
  static final _idleReview =
      LiveOpsReview(store: _idleStore, appVersion: '0.0.0');
  static final _idleDrops = LiveOpsDrops(
      store: _idleStore,
      calendar: DropCalendar('none', const []),
      appVersion: '0.0.0');
  static final _idleNotifications = LiveOpsNotifications(store: _idleStore);
}
