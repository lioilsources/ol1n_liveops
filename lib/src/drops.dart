import 'dart:convert';

import 'store.dart';

/// Where a drop stands on a given local day.
enum DropPhase {
  /// Not visible yet.
  hidden,

  /// Teaser: `preview_from` ≤ today < `start`.
  preview,

  /// `start` ≤ today ≤ `end`: the content is unlocked.
  live,

  /// After `end`. Bought content stays; the free sampler is gone.
  ended,
}

/// One drop (LIVEOPS plan §8.1) as the app sees it: the part of the
/// manifest `drops/<id>.yaml` that ships in the calendar. Dates are local
/// calendar days; content locked by date opens at local midnight.
class LiveOpsDrop {
  const LiveOpsDrop({
    required this.id,
    required this.kind,
    required this.start,
    required this.end,
    this.previewFrom,
    this.minAppVersion,
    this.title = const {},
    this.body = const {},
    this.productId,
    this.freeSampler = 0,
  });

  static const kinds = {
    'content_pack',
    'feature',
    'challenge',
    'seasonal',
    'major_update',
  };

  /// Drop id, also its deep link segment and its telemetry enum value.
  final String id;
  final String kind;
  final DateTime start;
  final DateTime end;
  final DateTime? previewFrom;

  /// Older app versions show "update the app" instead of the content.
  final String? minAppVersion;

  /// Language → text for the "News" card.
  final Map<String, String> title;
  final Map<String, String> body;
  final String? productId;

  /// Items free for the duration of the window (paid packs).
  final int freeSampler;

  static final _id = RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$');

  /// Null when the entry is malformed (it is skipped, never fatal).
  static LiveOpsDrop? fromJson(Map<String, dynamic> j) {
    try {
      final id = j['id'] as String;
      final kind = j['kind'] as String;
      final start = _date(j['start'] as String);
      final end = _date(j['end'] as String);
      final preview = j['preview_from'] as String?;
      if (!_id.hasMatch(id) || !kinds.contains(kind) || end.isBefore(start)) {
        return null;
      }
      return LiveOpsDrop(
        id: id,
        kind: kind,
        start: start,
        end: end,
        previewFrom: preview == null ? null : _date(preview),
        minAppVersion: j['min_app_version'] as String?,
        title: _texts(j['title']),
        body: _texts(j['body']),
        productId: j['product_id'] as String?,
        freeSampler: (j['free_sampler'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  static DateTime _date(String s) {
    final d = DateTime.parse(s);
    return DateTime.utc(d.year, d.month, d.day);
  }

  static Map<String, String> _texts(Object? o) => o is Map
      ? {for (final e in o.entries) '${e.key}': '${e.value}'}
      : const {};

  DropPhase phase(DateTime now) {
    final d = liveOpsDay(now);
    if (d > liveOpsDay(end)) return DropPhase.ended;
    if (d >= liveOpsDay(start)) return DropPhase.live;
    final p = previewFrom;
    if (p != null && d >= liveOpsDay(p)) return DropPhase.preview;
    return DropPhase.hidden;
  }

  /// This app version is too old for the drop's content.
  bool needsUpdate(String appVersion) {
    final min = minAppVersion;
    return min != null && compareVersions(appVersion, min) < 0;
  }

  /// Text in [lang], else English, else any.
  String? titleIn(String lang) => _pick(title, lang);
  String? bodyIn(String lang) => _pick(body, lang);

  static String? _pick(Map<String, String> m, String lang) =>
      m[lang] ?? m[lang.split(RegExp('[_-]')).first] ?? m['en'] ??
      m.values.firstOrNull;
}

/// `1.2.10` vs `1.2.9`: numeric parts, missing parts are 0, build suffixes
/// (`+5`, `-beta`) ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
        for (final p in v.split(RegExp('[+-]')).first.split('.'))
          int.tryParse(p) ?? 0,
      ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}

/// The drop calendar: the copy bundled with the app, optionally refreshed
/// from `olin.now/liveops/<slug>.json` (plan D8). The bundled copy always
/// works offline; a remote entry with the same id replaces the bundled one,
/// a remote file for another app or in another format is ignored.
///
/// ```json
/// {"v": 1, "app": "papanek", "drops": [
///   {"id": "velikonoce-2027", "kind": "content_pack",
///    "start": "2027-03-08", "end": "2027-04-05", "preview_from": "2027-03-01",
///    "min_app_version": "1.2.0", "product_id": "pack_velikonoce",
///    "free_sampler": 5,
///    "title": {"cs": "Velikonoční pečení"}, "body": {"cs": "…"}}
/// ]}
/// ```
class DropCalendar {
  DropCalendar(this.app, Iterable<LiveOpsDrop> drops)
      : drops = List<LiveOpsDrop>.unmodifiable(<LiveOpsDrop>[...drops]
          ..sort((a, b) => a.start.compareTo(b.start)));

  final String app;
  final List<LiveOpsDrop> drops;

  /// Null when [source] is not a v1 calendar of [app].
  static DropCalendar? parse(String app, String source) {
    try {
      final j = jsonDecode(source) as Map<String, dynamic>;
      if (j['v'] != 1 || j['app'] != app) return null;
      return DropCalendar(app, [
        for (final d in j['drops'] as List)
          ?LiveOpsDrop.fromJson(Map<String, dynamic>.from(d as Map)),
      ]);
    } catch (_) {
      return null;
    }
  }

  /// [remote] entries replace bundled ones with the same id.
  DropCalendar merge(DropCalendar? remote) {
    if (remote == null || remote.app != app) return this;
    final byId = {for (final d in drops) d.id: d};
    for (final d in remote.drops) {
      byId[d.id] = d;
    }
    return DropCalendar(app, byId.values);
  }

  LiveOpsDrop? byId(String id) {
    for (final d in drops) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Drops in [phase] on [now].
  List<LiveOpsDrop> inPhase(DateTime now, DropPhase phase) =>
      [for (final d in drops) if (d.phase(now) == phase) d];

  /// What the "News" card shows: live drops first, then previews.
  List<LiveOpsDrop> visible(DateTime now) => [
        ...inPhase(now, DropPhase.live),
        ...inPhase(now, DropPhase.preview),
      ];

  /// Content of [id] may be used today (live, or bought and ended is the
  /// app's call: ownership is not the calendar's business).
  bool isUnlocked(String id, DateTime now) =>
      byId(id)?.phase(now) == DropPhase.live;
}

/// The drop id in a deep link `https://olin.now/<slug>/d/<drop>` (plan §9),
/// or null. Query and fragment are ignored.
String? parseDropLink(Uri uri, String slug, {String host = 'olin.now'}) {
  if (uri.scheme != 'https' || uri.host != host) return null;
  final s = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (s.length != 3 || s[0] != slug || s[1] != 'd') return null;
  final id = s[2];
  return RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$').hasMatch(id) ? id : null;
}

/// The drop calendar at run time: what is visible, what the user has
/// already seen (the "New" badge), and the measuring of both.
class LiveOpsDrops {
  LiveOpsDrops({
    required this.store,
    required this.calendar,
    required this.appVersion,
    this.meter,
    DateTime Function()? clock,
  }) : now = clock ?? DateTime.now;

  static const kSeen = 'liveops_drops_seen';
  static const kRemote = 'liveops_drops_remote';
  static const kRemoteEtag = 'liveops_drops_etag';

  final LiveOpsStore store;
  final String appVersion;
  final LiveOpsMeter? meter;
  final DateTime Function() now;

  /// The bundled calendar merged with the last good remote copy.
  DropCalendar calendar;
  final Set<String> _seen = {};

  Future<void> init() async {
    try {
      _seen.addAll(
          (await store.read(kSeen) ?? '').split(',').where((s) => s.isNotEmpty));
      final cached = await store.read(kRemote);
      if (cached != null) {
        calendar = calendar.merge(DropCalendar.parse(calendar.app, cached));
      }
    } catch (_) {}
  }

  /// The ETag of the cached remote copy, for a conditional request.
  Future<String?> remoteEtag() async {
    try {
      return await store.read(kRemoteEtag);
    } catch (_) {
      return null;
    }
  }

  /// Apply a freshly downloaded calendar. Returns false (and keeps the old
  /// one) when it is not a valid calendar of this app. Downloading is the
  /// app's: a static GET of `olin.now/liveops/<slug>.json`, nothing is sent.
  Future<bool> applyRemote(String body, {String? etag}) async {
    final remote = DropCalendar.parse(calendar.app, body);
    if (remote == null) return false;
    calendar = calendar.merge(remote);
    try {
      await store.write(kRemote, body);
      if (etag != null) await store.write(kRemoteEtag, etag);
    } catch (_) {}
    return true;
  }

  List<LiveOpsDrop> get visible => calendar.visible(now());

  /// A live drop the user has not seen yet ("New" badge).
  bool get hasNew =>
      calendar.inPhase(now(), DropPhase.live).any((d) => !_seen.contains(d.id));

  bool isNew(String id) => !_seen.contains(id);

  bool needsUpdate(String id) =>
      calendar.byId(id)?.needsUpdate(appVersion) ?? false;

  /// The card of [id] was shown. Counted once per drop and device.
  void markSeen(String id) {
    if (calendar.byId(id) == null || !_seen.add(id)) return;
    meter?.call('drop_seen', {'drop': id});
    try {
      store.write(kSeen, _seen.join(',')).catchError((Object _) {});
    } catch (_) {}
  }

  /// The user opened [id] from [via]: `apple_event`, `cpp`, `play_promo`,
  /// `notif`, `card` or `web`.
  void opened(String id, String via) {
    if (calendar.byId(id) == null) return;
    markSeen(id);
    meter?.call('drop_open', {'drop': id, 'via': via});
  }
}
