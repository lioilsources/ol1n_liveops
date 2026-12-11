import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:in_app_review/in_app_review.dart';

import 'review_rules.dart';
import 'store.dart';

/// The native review dialog and the store page. Swappable for tests.
abstract interface class ReviewPlatform {
  Future<bool> isAvailable();

  /// The native dialog. The store decides whether it actually shows, and the
  /// app never learns the outcome.
  Future<void> requestReview();

  /// The app's store page (iOS: the write-review page).
  Future<void> openStoreListing({String? appStoreId});
}

/// [ReviewPlatform] over the `in_app_review` plugin.
class InAppReviewPlatform implements ReviewPlatform {
  const InAppReviewPlatform();

  @override
  Future<bool> isAvailable() => InAppReview.instance.isAvailable();

  @override
  Future<void> requestReview() => InAppReview.instance.requestReview();

  @override
  Future<void> openStoreListing({String? appStoreId}) =>
      InAppReview.instance.openStoreListing(appStoreId: appStoreId);
}

/// The review prompt (LIVEOPS plan §7). Ask for a review only through
/// [happyMoment], right after something went well; report trouble through
/// [negativeSignal]; the settings row uses [openStorePage].
///
/// Forbidden, in code and in review: an own star dialog, a "do you like the
/// app?" question before the dialog, any reward for rating, a button that
/// calls the native dialog.
class LiveOpsReview with WidgetsBindingObserver {
  LiveOpsReview({
    required this.store,
    required this.appVersion,
    this.appStoreId,
    this.kids = false,
    this.rules = const ReviewRules(),
    this.platform = const InAppReviewPlatform(),
    this.meter,
    this.delay = const Duration(milliseconds: 1500),
    DateTime Function()? clock,
  }) : now = clock ?? DateTime.now;

  static const kInstallDay = 'liveops_install_day';
  static const kActiveDays = 'liveops_active_days';
  static const kLastActiveDay = 'liveops_last_active_day';
  static const kCoreActions = 'liveops_core_actions';
  static const kVersion = 'liveops_version';
  static const kVersionDays = 'liveops_version_days';
  static const kNegativeDay = 'liveops_negative_day';
  static const kRequests = 'liveops_review_requests';

  /// A return after longer than this in the background starts a new session
  /// (the same rule as `ol1n_telemetry`).
  static const sessionGap = Duration(minutes: 30);

  final LiveOpsStore store;
  final String appVersion;

  /// Numeric App Store id; without it iOS cannot open the store page.
  final String? appStoreId;
  final bool kids;
  final ReviewRules rules;
  final ReviewPlatform platform;
  final LiveOpsMeter? meter;

  /// Wait after [happyMoment], so the success animation can finish.
  final Duration delay;
  final DateTime Function() now;

  bool _ready = false;
  bool _observing = false;
  int _installDay = 0;
  int _activeDays = 0;
  int? _lastActiveDay;
  int _coreActions = 0;
  int _versionDays = 0;
  int? _negativeDay;
  List<int> _requests = [];
  Duration _session = Duration.zero;
  DateTime? _fgSince;
  DateTime? _bgSince;
  DateTime? _paywallClosedAt;
  Timer? _pending;
  Future<void> _io = Future.value();

  /// Store writes still in flight (tests).
  Future<void> get idle => _io;

  /// Load the state and count today as an active day. Called by
  /// `Ol1nLiveOps.init`.
  Future<void> init({bool observeLifecycle = true}) async {
    if (_ready) return;
    final t = now();
    _fgSince = t;
    final today = liveOpsDay(t);
    try {
      _installDay = _int(await store.read(kInstallDay)) ?? today;
      _activeDays = _int(await store.read(kActiveDays)) ?? 0;
      _lastActiveDay = _int(await store.read(kLastActiveDay));
      _coreActions = _int(await store.read(kCoreActions)) ?? 0;
      _negativeDay = _int(await store.read(kNegativeDay));
      _requests = [
        for (final s in (await store.read(kRequests) ?? '').split(','))
          ?_int(s),
      ];
      final version = await store.read(kVersion);
      // A new version: today, if already counted, is its first active day.
      _versionDays = version == appVersion
          ? _int(await store.read(kVersionDays)) ?? 0
          : (_lastActiveDay == today ? 1 : 0);
      _write(kInstallDay, '$_installDay');
      _write(kVersion, appVersion);
      _write(kVersionDays, '$_versionDays');
    } catch (_) {}
    _ready = true;
    _markActive(today);
    if (observeLifecycle) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observing = true;
      } catch (_) {}
    }
  }

  void dispose() {
    _cancelPending();
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    _observing = false;
  }

  void _markActive(int day) {
    if (_lastActiveDay == day) return;
    _lastActiveDay = day;
    _activeDays++;
    _versionDays++;
    _write(kLastActiveDay, '$day');
    _write(kActiveDays, '$_activeDays');
    _write(kVersionDays, '$_versionDays');
  }

  // ── Signals from the app ──

  /// The app's main action happened (`photo_saved`, `run_finished`, ...).
  /// Called by `Ol1nLiveOps.coreAction`.
  void recordCoreAction() {
    _coreActions++;
    _write(kCoreActions, '$_coreActions');
  }

  /// An error, a thumbs down, a refund: no review prompt for 14 days.
  void negativeSignal([String reason = '']) {
    _negativeDay = liveOpsDay(now());
    _write(kNegativeDay, '$_negativeDay');
    _cancelPending();
  }

  /// The paywall was closed without a purchase.
  void paywallClosed() {
    _paywallClosedAt = now();
    _cancelPending();
  }

  void _cancelPending() {
    _pending?.cancel();
    _pending = null;
  }

  /// Something went well. If every rule agrees, the native dialog is asked
  /// for after [delay]. Returns the verdict (for tests and debug logs).
  /// In a kids app, only a call from the parent zone may ask.
  ReviewVerdict happyMoment(String moment, {bool parentZone = false}) {
    final v = verdict(parentZone: parentZone);
    if (v != ReviewVerdict.ok || _pending != null) return v;
    _pending = Timer(delay, () {
      _pending = null;
      if (_bgSince != null) return; // went to the background meanwhile
      unawaited(_request(moment));
    });
    return v;
  }

  Future<void> _request(String moment) async {
    try {
      if (!await platform.isAvailable()) return;
      final today = liveOpsDay(now());
      _requests = [..._requests.where((d) => today - d < 365), today];
      _write(kRequests, _requests.join(','));
      meter?.call('review_requested', {'moment': moment});
      await platform.requestReview();
    } catch (_) {}
  }

  /// The "Rate the app" row in settings: always the store page, never the
  /// native dialog (Google forbids calling it from a button).
  Future<void> openStorePage() async {
    meter?.call('store_review_link', const {});
    try {
      await platform.openStoreListing(appStoreId: appStoreId);
    } catch (_) {}
  }

  /// What [happyMoment] would decide now.
  ReviewVerdict verdict({bool parentZone = false}) {
    if (!_ready) return ReviewVerdict.fewActiveDays;
    final t = now();
    final paywall = _paywallClosedAt;
    return decideReview(
      rules,
      ReviewState(
        today: liveOpsDay(t),
        installDay: _installDay,
        activeDays: _activeDays,
        coreActions: _coreActions,
        activeDaysOnVersion: _versionDays,
        sessionLength: _sessionLength(t),
        lastNegativeDay: _negativeDay,
        requestDays: _requests,
        paywallClosedAgo: paywall == null ? null : t.difference(paywall),
      ),
      kids: kids,
      parentZone: parentZone,
    );
  }

  Duration _sessionLength(DateTime t) {
    final fg = _fgSince;
    return fg == null ? _session : _session + t.difference(fg);
  }

  // ── Lifecycle ──

  void appPaused() {
    if (_bgSince != null) return;
    final t = now();
    _bgSince = t;
    final fg = _fgSince;
    if (fg != null) _session += t.difference(fg);
    _fgSince = null;
    _cancelPending();
  }

  void appResumed() {
    final bg = _bgSince;
    if (bg == null) return;
    final t = now();
    _bgSince = null;
    _fgSince = t;
    if (t.difference(bg) > sessionGap) {
      _session = Duration.zero;
      _paywallClosedAt = null;
    }
    if (_ready) _markActive(liveOpsDay(t));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        appResumed();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        appPaused();
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _write(String key, String value) {
    _io = _io.then((_) => store.write(key, value)).catchError((Object _) {});
  }

  static int? _int(String? s) => s == null ? null : int.tryParse(s);
}
