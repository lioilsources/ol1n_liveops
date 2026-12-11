import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_liveops/ol1n_liveops.dart';

String calendarJson(String app, List<Map<String, Object>> drops) =>
    jsonEncode({'v': 1, 'app': app, 'drops': drops});

final easter = {
  'id': 'velikonoce-2027',
  'kind': 'content_pack',
  'start': '2027-03-08',
  'end': '2027-04-05',
  'preview_from': '2027-03-01',
  'min_app_version': '1.2.0',
  'product_id': 'pack_velikonoce',
  'free_sampler': 5,
  'title': {'cs': 'Velikonoční pečení', 'en': 'Easter baking'},
};

final xmas = {
  'id': 'cukrovi-2026',
  'kind': 'seasonal',
  'start': '2026-12-10',
  'end': '2026-12-31',
  'title': {'cs': 'Cukroví'},
};

void main() {
  group('calendar', () {
    final cal = DropCalendar.parse('papanek', calendarJson('papanek', [easter, xmas]))!;

    test('parses, sorts by start, skips what is malformed', () {
      expect([for (final d in cal.drops) d.id], ['cukrovi-2026', 'velikonoce-2027']);
      final bad = DropCalendar.parse(
          'papanek',
          calendarJson('papanek', [
            xmas,
            {...xmas, 'id': 'Bad Id'},
            {...xmas, 'id': 'x2', 'kind': 'lottery'},
            {...xmas, 'id': 'x3', 'end': '2026-12-01'},
            {'id': 'x4'},
          ]))!;
      expect([for (final d in bad.drops) d.id], ['cukrovi-2026']);
    });

    test('a calendar of another app or version is refused', () {
      expect(DropCalendar.parse('kirian', calendarJson('papanek', [xmas])), isNull);
      expect(DropCalendar.parse('papanek', '{"v":2,"app":"papanek","drops":[]}'),
          isNull);
      expect(DropCalendar.parse('papanek', 'not json'), isNull);
    });

    test('phases follow local calendar days, edges included', () {
      final d = cal.byId('velikonoce-2027')!;
      expect(d.phase(DateTime(2027, 2, 28, 23, 59)), DropPhase.hidden);
      expect(d.phase(DateTime(2027, 3, 1, 0, 1)), DropPhase.preview);
      expect(d.phase(DateTime(2027, 3, 7, 23, 59)), DropPhase.preview);
      expect(d.phase(DateTime(2027, 3, 8)), DropPhase.live);
      expect(d.phase(DateTime(2027, 4, 5, 23, 59)), DropPhase.live);
      expect(d.phase(DateTime(2027, 4, 6)), DropPhase.ended);
      final x = cal.byId('cukrovi-2026')!;
      expect(x.phase(DateTime(2026, 12, 9)), DropPhase.hidden); // no preview
      expect(cal.isUnlocked('cukrovi-2026', DateTime(2026, 12, 10)), isTrue);
      expect(cal.isUnlocked('velikonoce-2027', DateTime(2026, 12, 10)), isFalse);
    });

    test('visible: live first, then previews', () {
      final both = DropCalendar('papanek', [
        LiveOpsDrop.fromJson({...easter, 'start': '2026-12-20', 'end': '2027-01-10',
            'preview_from': '2026-12-12'})!,
        LiveOpsDrop.fromJson(xmas)!,
      ]);
      expect([for (final d in both.visible(DateTime(2026, 12, 15))) d.id],
          ['cukrovi-2026', 'velikonoce-2027']);
    });

    test('remote entries replace bundled ones by id', () {
      final remote = DropCalendar.parse(
          'papanek', calendarJson('papanek', [{...xmas, 'end': '2027-01-06'}]))!;
      final m = cal.merge(remote);
      expect(m.drops.length, 2);
      expect(m.byId('cukrovi-2026')!.end, DateTime.utc(2027, 1, 6));
      expect(cal.merge(null), same(cal));
    });

    test('old app versions need an update', () {
      final d = cal.byId('velikonoce-2027')!;
      expect(d.needsUpdate('1.1.9'), isTrue);
      expect(d.needsUpdate('1.2.0'), isFalse);
      expect(d.needsUpdate('1.10.0+3'), isFalse);
      expect(compareVersions('1.2', '1.2.0'), 0);
      expect(compareVersions('2.0.0-beta', '1.9.9'), 1);
    });

    test('texts: language, base language, English, any', () {
      final d = cal.byId('velikonoce-2027')!;
      expect(d.titleIn('cs'), 'Velikonoční pečení');
      expect(d.titleIn('en_GB'), 'Easter baking');
      expect(d.titleIn('ja'), 'Easter baking');
      expect(cal.byId('cukrovi-2026')!.titleIn('ja'), 'Cukroví');
    });
  });

  group('deep links', () {
    test('only https://olin.now/<slug>/d/<drop>', () {
      Uri u(String s) => Uri.parse(s);
      expect(parseDropLink(u('https://olin.now/papanek/d/cukrovi-2026'), 'papanek'),
          'cukrovi-2026');
      expect(parseDropLink(u('https://olin.now/papanek/d/cukrovi-2026/?utm=x#a'),
          'papanek'), 'cukrovi-2026');
      for (final bad in [
        'http://olin.now/papanek/d/x',
        'https://evil.now/papanek/d/x',
        'https://olin.now/kirian/d/x',
        'https://olin.now/papanek/x',
        'https://olin.now/papanek/d/X%20Y',
        'https://olin.now/papanek/d/a/b',
      ]) {
        expect(parseDropLink(u(bad), 'papanek'), isNull, reason: bad);
      }
    });
  });

  group('runtime', () {
    late MemoryLiveOpsStore store;
    late List<String> metered;
    var clock = DateTime(2026, 12, 12, 9);

    LiveOpsDrops make() => LiveOpsDrops(
          store: store,
          calendar: DropCalendar.parse(
              'papanek', calendarJson('papanek', [easter, xmas]))!,
          appVersion: '1.1.0',
          meter: (e, p) => metered.add('$e $p'),
          clock: () => clock,
        );

    setUp(() {
      store = MemoryLiveOpsStore();
      metered = [];
      clock = DateTime(2026, 12, 12, 9);
    });

    test('new badge until seen; seen counted once, remembered', () async {
      var d = make();
      await d.init();
      expect(d.hasNew, isTrue);
      d.markSeen('cukrovi-2026');
      d.markSeen('cukrovi-2026');
      d.markSeen('unknown');
      expect(d.hasNew, isFalse);
      expect(metered, ['drop_seen {drop: cukrovi-2026}']);
      await Future<void>.delayed(Duration.zero);
      d = make();
      await d.init();
      expect(d.hasNew, isFalse);
    });

    test('opened: seen + drop_open with via', () async {
      final d = make();
      await d.init();
      d.opened('cukrovi-2026', 'notif');
      expect(metered, [
        'drop_seen {drop: cukrovi-2026}',
        'drop_open {drop: cukrovi-2026, via: notif}',
      ]);
      expect(d.needsUpdate('velikonoce-2027'), isTrue);
    });

    test('a good remote copy is kept across launches, a bad one ignored',
        () async {
      var d = make();
      await d.init();
      expect(await d.applyRemote('garbage'), isFalse);
      expect(
          await d.applyRemote(
              calendarJson('papanek', [
                {...xmas, 'id': 'svaty-martin', 'start': '2026-12-01'}
              ]),
              etag: 'W/"1"'),
          isTrue);
      expect(d.calendar.drops.length, 3);
      d = make();
      await d.init();
      expect(d.calendar.byId('svaty-martin'), isNotNull);
      expect(await d.remoteEtag(), 'W/"1"');
    });
  });

  group('notification policy', () {
    const p = NotificationPolicy();
    final cal = DropCalendar('papanek', [
      for (final (id, start, end) in [
        ('a', '2026-12-10', '2026-12-20'),
        ('b', '2026-12-15', '2026-12-31'),
        ('c', '2026-12-24', '2026-12-26'),
        ('d', '2027-01-05', '2027-01-20'),
        ('old', '2026-11-01', '2026-11-30'),
        ('far', '2027-06-01', '2027-06-10'),
      ])
        LiveOpsDrop.fromJson({'id': id, 'kind': 'seasonal', 'start': start, 'end': end})!,
    ]);

    test('ask only after the first core action, once', () {
      expect(p.mayAsk(coreActions: 0, askedBefore: false), isFalse);
      expect(p.mayAsk(coreActions: 1, askedBefore: false), isTrue);
      expect(p.mayAsk(coreActions: 9, askedBefore: true), isFalse);
    });

    test('one per drop, two per month, within the horizon', () {
      final plan = p.plan(cal, DateTime(2026, 12, 1, 8),
          notified: {}, sentMonths: []);
      expect([for (final (d, at) in plan) '${d.id}@${at.month}/${at.day} ${at.hour}h'],
          ['a@12/10 10h', 'b@12/15 10h', 'd@1/5 10h']);
      final again = p.plan(cal, DateTime(2026, 12, 1, 8),
          notified: {'a'}, sentMonths: [2026 * 12 + 11]);
      expect([for (final (d, _) in again) d.id], ['b', 'd']);
    });

    test('a drop already running is announced tomorrow, if still on', () {
      final plan = p.plan(cal, DateTime(2026, 12, 25, 12),
          notified: {'a', 'b'}, sentMonths: []);
      expect([for (final (d, at) in plan) '${d.id}@${at.month}/${at.day}'],
          ['c@12/26', 'd@1/5']);
      final late = p.plan(cal, DateTime(2026, 12, 26, 12),
          notified: {'a', 'b'}, sentMonths: []);
      expect([for (final (d, _) in late) d.id], ['d']);
    });
  });
}
