// Regression tests for readiness DRIFTING through the day (#128 — "morning it
// was 49, now 45").
//
// Root cause: a day stays recomputable for ~48 h and every re-derive overwrites
// the persisted readiness scalar; as the night's flash finishes draining and the
// trailing 28-day baseline shifts, the surfaced value legitimately moves. The fix
// FREEZES the morning headline once today's overnight is genuinely COMPLETE and
// pins that first value for the rest of the day.
//
// `nextFrozenHeadline` is the pure decision at the heart of that freeze. These
// tests pin its semantics: the headline does NOT move after the first
// complete-overnight settle, and a new day resets it.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('nextFrozenHeadline', () {
    const d1 = '2026-07-21';
    const d2 = '2026-07-22';

    test('before a complete overnight → no pin (headline tracks the live value)',
        () {
      final pin = nextFrozenHeadline(
        today: d1,
        overnightComplete: false,
        liveReadiness: 49,
        current: null,
      );
      expect(pin, isNull);
    });

    test('first complete overnight → pins the live value', () {
      final pin = nextFrozenHeadline(
        today: d1,
        overnightComplete: true,
        liveReadiness: 49,
        current: null,
      );
      expect(pin, isNotNull);
      expect(pin!.day, d1);
      expect(pin.value, 49);
    });

    test('absent readiness at completion → still no pin', () {
      final pin = nextFrozenHeadline(
        today: d1,
        overnightComplete: true,
        liveReadiness: null,
        current: null,
      );
      expect(pin, isNull);
    });

    test(
        'ready→ready with a changing value → the frozen headline does NOT move '
        'after the first complete settle', () {
      // Morning: the overnight completes and 49 is pinned.
      var frozen = nextFrozenHeadline(
        today: d1,
        overnightComplete: true,
        liveReadiness: 49,
        current: null,
      );
      expect(frozen, isNotNull);
      expect(frozen!.value, 49);

      // Midday re-derive: baseline shifted, the live value dropped to 45 — the
      // exact drift from #128. The pin must hold.
      frozen = nextFrozenHeadline(
        today: d1,
        overnightComplete: true,
        liveReadiness: 45,
        current: frozen,
      );
      expect(frozen!.value, 49, reason: 'a lower re-derive must not move it');

      // Afternoon re-derive that would RAISE it: still pinned (product call —
      // stability wins over a same-day improvement).
      frozen = nextFrozenHeadline(
        today: d1,
        overnightComplete: true,
        liveReadiness: 53,
        current: frozen,
      );
      expect(frozen!.value, 49, reason: 'a higher re-derive must not move it');
    });

    test('a new day → the prior pin is dropped and re-pins on completion', () {
      final day1Pin = (day: d1, value: 49);

      // New day, overnight not complete yet → the day-1 pin no longer applies
      // (getToday also guards by day, but the decision drops it too).
      var frozen = nextFrozenHeadline(
        today: d2,
        overnightComplete: false,
        liveReadiness: 61,
        current: day1Pin,
      );
      expect(frozen, isNull, reason: 'yesterday\'s pin must not carry over');

      // Day-2 overnight completes → a fresh pin for the new day.
      frozen = nextFrozenHeadline(
        today: d2,
        overnightComplete: true,
        liveReadiness: 61,
        current: day1Pin,
      );
      expect(frozen, isNotNull);
      expect(frozen!.day, d2);
      expect(frozen.value, 61);
    });

    test(
        'settling before completion then completing → pins the COMPLETE-night '
        'value, not the partial one', () {
      // Early morning: overnight present but not yet complete → no pin; the live
      // partial-night 70 is shown but never frozen.
      var frozen = nextFrozenHeadline(
        today: d1,
        overnightComplete: false,
        liveReadiness: 70,
        current: null,
      );
      expect(frozen, isNull);

      // Once the night is genuinely complete the (now different) value pins.
      frozen = nextFrozenHeadline(
        today: d1,
        overnightComplete: true,
        liveReadiness: 66,
        current: frozen,
      );
      expect(frozen!.value, 66, reason: 'the complete-night value is pinned');
    });

    test('an explicit sleep correction can replace or unset the current pin', () {
      final current = (day: d1, value: 49);
      expect(
        nextFrozenHeadline(
          today: d1,
          overnightComplete: true,
          liveReadiness: 66,
          current: current,
          refresh: true,
        ),
        (day: d1, value: 66),
      );
      expect(
        nextFrozenHeadline(
          today: d1,
          overnightComplete: false,
          liveReadiness: null,
          current: current,
          refresh: true,
        ),
        isNull,
      );
    });
  });

  group('stored morning readiness pin', () {
    late String dbPath;

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = 'openstrap_readiness_freeze_test.db';
      dbPath = p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName);
    });

    setUp(() => databaseFactory.deleteDatabase(dbPath));

    tearDown(() async {
      await LocalDb.close();
      await databaseFactory.deleteDatabase(dbPath);
    });

    Future<void> saveNight(
      String day, {
      required int version,
      double? readiness,
      double? early,
      double? lnRmssd,
      double? whoop,
      String windowJson = '{}',
    }) =>
        LocalDb.putDayResult(
          dayId: day,
          algoVersion: version,
          payloadJson: jsonEncode({
            'date': day,
            'sleep': {
              'accounting': {
                'value': {'tst_sec': 7 * 3600},
              },
            },
            'scalars': {
              'readiness': readiness,
              'readiness_early': early,
              'ln_rmssd': lnRmssd,
            },
          }),
          windowJson: windowJson,
          readiness: readiness,
          source: 'band',
          series: {
            'readiness': readiness,
            'ln_rmssd': lnRmssd,
            'whoop_readiness': ?whoop,
          },
        );

    test('only today’s valid Koop result can use the frozen score', () async {
      final now = DateTime.now();
      final today = dayLabelOf(now);
      final previous = dayLabelOf(DateTime(now.year, now.month, now.day - 1));
      final repo = LocalRepositoryImpl(getProfileMap: () => null);
      await saveNight(previous, version: kAlgoVersion - 1, readiness: 63);
      await saveNight(today, version: kAlgoVersion - 1, readiness: 70);
      await LocalDb.refreshComputeFreshness();

      Future<List<dynamic>> trendValues() async => [
            for (final point in (await repo.getChart('readiness'))['points'])
              point['v'],
          ];
      Future<Map> daily() async => (await repo.getToday())['daily'] as Map;

      await LocalDb.setFrozenHeadline(previous, 82);
      expect((await repo.getDayOverview(previous))['readiness'], 63);
      expect(await trendValues(), [63, 70]);

      await LocalDb.setFrozenHeadline(today, 75);
      expect((await daily())['readiness']['value'], 75);
      expect(await trendValues(), [63, 75]);

      await saveNight(today, version: kAlgoVersion, early: 59, whoop: 65);
      expect((await daily())['readiness']['value'], '—');
      expect((await daily())['readiness_early']['value'], 59);
      expect(await trendValues(), [63, 65], reason: 'WHOOP reference only');
    });

    test('reanalysing a rejected night clears its pin and stale HRV sample',
        () async {
      final now = DateTime.now();
      final today = dayLabelOf(now);
      final start =
          DateTime(now.year, now.month, now.day, 7).millisecondsSinceEpoch ~/
              1000;
      final end = start + 3600;
      final prior = [
        for (var days = 4; days >= 1; days--)
          dayLabelOf(DateTime(now.year, now.month, now.day - days)),
      ];
      for (var i = 0; i < prior.length; i++) {
        await saveNight(prior[i], version: kAlgoVersion - 1, lnRmssd: 3.8 + i / 10);
      }
      await saveNight(
        today,
        version: kAlgoVersion - 1,
        readiness: 70,
        lnRmssd: 4.5,
        windowJson: jsonEncode({
          'onset_ms': start * 1000,
          'offset_ms': end * 1000,
        }),
      );
      await LocalDb.setFrozenHeadline(today, 75);
      final db = await LocalDb.instance;
      final batch = db.batch();
      for (var i = 0; i < end - start; i++) {
        batch.insert('decoded_onehz', {
          'device_id': LocalDb.kPrimaryDeviceId,
          'rec_ts': start + i,
          'ts_ms': (start + i) * 1000,
          'counter': i,
          'hr': 90 + i % 5,
          'ax': 0.1 * (i % 5),
          'ay': 0.1,
          'az': 0.9,
          'device_family': 'gen4',
        });
      }
      await batch.commit(noResult: true);
      await LocalDb.putSleepOverride(
        dayId: today,
        onsetTs: start,
        offsetTs: end,
        source: 'rejected',
      );

      final engine = DerivationEngine();
      expect(
        await engine.runDays(
          const Profile(),
          {today},
          waitForTurn: true,
          refreshFrozenRecovery: true,
        ),
        1,
      );
      final row = (await LocalDb.dayResult(today))!;
      final payload = jsonDecode(row['payload_json'] as String) as Map;
      expect(payload['sleep_source'], 'rejected');
      expect(payload['scalars']['readiness'], isNull);
      expect(payload['clinical']['readiness_lnrmssd']['value'], '—');
      expect(await LocalDb.frozenHeadline(), isNull);
      final history = await LocalDb.metricSeries('ln_rmssd');
      expect(history.map((sample) => sample['date']), prior);
    });
  });
}
