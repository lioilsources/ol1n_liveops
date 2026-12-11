/// The review prompt rules (LIVEOPS plan §7), as pure data and one pure
/// function, so every edge is pinned by tests and every app behaves the same.
library;

/// Thresholds. The defaults are the plan's; an app may change
/// [minCoreActions] only (`coreActionThreshold` in the config).
class ReviewRules {
  const ReviewRules({
    this.minActiveDays = 3,
    this.minCoreActions = 5,
    this.minDaysSinceInstall = 2,
    this.minSession = const Duration(seconds: 60),
    this.negativeCooldownDays = 14,
    this.minDaysBetweenRequests = 120,
    this.maxRequestsPerYear = 3,
    this.minActiveDaysOnVersion = 2,
    this.paywallCooldown = const Duration(minutes: 10),
  });

  /// Distinct local days on which the app was opened.
  final int minActiveDays;

  /// `coreAction` calls in total.
  final int minCoreActions;
  final int minDaysSinceInstall;

  /// Foreground time of the current session.
  final Duration minSession;

  /// No `negativeSignal` in this many days.
  final int negativeCooldownDays;
  final int minDaysBetweenRequests;

  /// Requests in the last 365 days must stay below this (iOS shows the
  /// dialog at most 3 times in 365 days anyway).
  final int maxRequestsPerYear;

  /// After an update, not before the 2nd active day on the new version.
  final int minActiveDaysOnVersion;

  /// Never right after a closed paywall.
  final Duration paywallCooldown;
}

/// Everything the decision depends on. Days are local calendar days
/// (`liveOpsDay`).
class ReviewState {
  const ReviewState({
    required this.today,
    required this.installDay,
    required this.activeDays,
    required this.coreActions,
    required this.activeDaysOnVersion,
    required this.sessionLength,
    this.lastNegativeDay,
    this.requestDays = const [],
    this.paywallClosedAgo,
  });

  final int today;
  final int installDay;
  final int activeDays;
  final int coreActions;
  final int activeDaysOnVersion;
  final Duration sessionLength;
  final int? lastNegativeDay;

  /// Days of earlier requests, any order.
  final List<int> requestDays;

  /// Time since the paywall was last closed in this session, if it was.
  final Duration? paywallClosedAgo;
}

/// Why the dialog was (not) asked for. [ok] is the only yes.
enum ReviewVerdict {
  ok,
  kidsOutsideParentZone,
  fewActiveDays,
  fewCoreActions,
  tooSoonAfterInstall,
  shortSession,
  recentNegative,
  recentRequest,
  yearlyLimit,
  freshUpdate,
  afterPaywall,
}

/// The first rule that says no, or [ReviewVerdict.ok].
ReviewVerdict decideReview(
  ReviewRules r,
  ReviewState s, {
  bool kids = false,
  bool parentZone = false,
}) {
  if (kids && !parentZone) return ReviewVerdict.kidsOutsideParentZone;
  if (s.activeDays < r.minActiveDays) return ReviewVerdict.fewActiveDays;
  if (s.coreActions < r.minCoreActions) return ReviewVerdict.fewCoreActions;
  if (s.today - s.installDay < r.minDaysSinceInstall) {
    return ReviewVerdict.tooSoonAfterInstall;
  }
  if (s.sessionLength < r.minSession) return ReviewVerdict.shortSession;
  final neg = s.lastNegativeDay;
  if (neg != null && s.today - neg < r.negativeCooldownDays) {
    return ReviewVerdict.recentNegative;
  }
  if (s.requestDays.any((d) => s.today - d < r.minDaysBetweenRequests)) {
    return ReviewVerdict.recentRequest;
  }
  final inYear = s.requestDays.where((d) => s.today - d < 365).length;
  if (inYear >= r.maxRequestsPerYear) return ReviewVerdict.yearlyLimit;
  if (s.activeDaysOnVersion < r.minActiveDaysOnVersion) {
    return ReviewVerdict.freshUpdate;
  }
  final p = s.paywallClosedAgo;
  if (p != null && p < r.paywallCooldown) return ReviewVerdict.afterPaywall;
  return ReviewVerdict.ok;
}
