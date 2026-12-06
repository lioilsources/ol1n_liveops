import 'drops.dart';
import 'store.dart';

/// The app's local notifications, behind an interface so the package needs
/// no plugin (`flutter_local_notifications` is a few lines in the app).
/// Local only: no server, no push token.
abstract interface class LiveOpsNotifier {
  /// Ask the system for permission. True when granted.
  Future<bool> requestPermission();

  /// Schedule one notification at [at] (local time); [payload] is the drop
  /// id, handed back to `Ol1nLiveOps.drops.opened(id, 'notif')` on tap.
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
  });

  Future<void> cancelAll();
}

/// The notification policy (LIVEOPS plan §9, D3), pure:
/// - ask for permission only after the first core action, never at the
///   first launch, and only once;
/// - at most one notification per drop and two per calendar month;
/// - a kids app: only the parent may switch them on (the app's parent zone
///   calls [LiveOpsNotifications.askPermission]).
class NotificationPolicy {
  const NotificationPolicy({this.perMonth = 2, this.hour = 10});

  final int perMonth;

  /// Local hour of the day a drop notification goes out on the start day.
  final int hour;

  bool mayAsk({required int coreActions, required bool askedBefore}) =>
      coreActions >= 1 && !askedBefore;

  /// Drops to schedule, in order: live or upcoming within [horizon], not
  /// notified before, at most [perMonth] per calendar month counting
  /// [sentMonths] (one entry per notification already scheduled: `y*12+m-1`).
  List<(LiveOpsDrop, DateTime)> plan(
    DropCalendar calendar,
    DateTime now, {
    required Set<String> notified,
    required List<int> sentMonths,
    Duration horizon = const Duration(days: 62),
  }) {
    final out = <(LiveOpsDrop, DateTime)>[];
    final perMonthCount = <int, int>{};
    for (final m in sentMonths) {
      perMonthCount[m] = (perMonthCount[m] ?? 0) + 1;
    }
    for (final d in calendar.drops) {
      if (notified.contains(d.id)) continue;
      var at = DateTime(d.start.year, d.start.month, d.start.day, hour);
      if (at.isBefore(now)) {
        // Already started: tomorrow at the hour, if still running then.
        final t = DateTime(now.year, now.month, now.day + 1, hour);
        if (liveOpsDay(t) > liveOpsDay(d.end)) continue;
        at = t;
      }
      if (at.isAfter(now.add(horizon))) continue;
      final month = at.year * 12 + at.month - 1;
      if ((perMonthCount[month] ?? 0) >= perMonth) continue;
      perMonthCount[month] = (perMonthCount[month] ?? 0) + 1;
      out.add((d, at));
    }
    return out;
  }
}

/// Runs [NotificationPolicy] against the app's [LiveOpsNotifier].
class LiveOpsNotifications {
  LiveOpsNotifications({
    required this.store,
    this.notifier,
    this.policy = const NotificationPolicy(),
    this.meter,
    DateTime Function()? clock,
  }) : now = clock ?? DateTime.now;

  static const kAsked = 'liveops_notif_asked';
  static const kGranted = 'liveops_notif_granted';
  static const kNotified = 'liveops_notif_drops';
  static const kMonths = 'liveops_notif_months';

  final LiveOpsStore store;
  final LiveOpsNotifier? notifier;
  final NotificationPolicy policy;
  final LiveOpsMeter? meter;
  final DateTime Function() now;

  /// Ask for permission if the policy allows (call it after a core action).
  /// Returns whether notifications are on.
  Future<bool> askPermission({required int coreActions}) async {
    final n = notifier;
    if (n == null) return false;
    try {
      if (await store.read(kGranted) == 'true') return true;
      final asked = await store.read(kAsked) == 'true';
      if (!policy.mayAsk(coreActions: coreActions, askedBefore: asked)) {
        return false;
      }
      await store.write(kAsked, 'true');
      final ok = await n.requestPermission();
      await store.write(kGranted, '$ok');
      meter?.call('notif_optin', {'result': ok ? 'granted' : 'denied'});
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Schedule what the policy allows for [calendar]. Call at launch and
  /// after the calendar changed. [text] gives title and body of a drop in
  /// the app's language (null skips the drop).
  Future<int> schedule(
    DropCalendar calendar,
    (String, String)? Function(LiveOpsDrop) text,
  ) async {
    final n = notifier;
    if (n == null) return 0;
    try {
      if (await store.read(kGranted) != 'true') return 0;
      final notified = {
        for (final s in (await store.read(kNotified) ?? '').split(','))
          if (s.isNotEmpty) s,
      };
      final months = [
        for (final s in (await store.read(kMonths) ?? '').split(','))
          ?int.tryParse(s),
      ];
      var count = 0;
      for (final (d, at) in policy.plan(calendar, now(),
          notified: notified, sentMonths: months)) {
        final t = text(d);
        if (t == null) continue;
        await n.schedule(
            id: d.id.hashCode & 0x7fffffff,
            at: at,
            title: t.$1,
            body: t.$2,
            payload: d.id);
        notified.add(d.id);
        months.add(at.year * 12 + at.month - 1);
        count++;
      }
      await store.write(kNotified, notified.join(','));
      await store.write(kMonths, months.join(','));
      return count;
    } catch (_) {
      return 0;
    }
  }
}
