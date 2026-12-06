// Home and Strain render the same day's interim activity while its result
// is being derived, then switch to its stored activity together.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/compute/whoop_calibration.dart' show whoopDayStrain;
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/ui2/activity/day_strain.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_day_strain_steps_test.db';
  });

  setUp(() async {
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  tearDown(() async {
    await LocalDb.close();
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  final repo = LocalRepositoryImpl(getProfileMap: () => null);
  final now = DateTime.now();
  final today = todayLabel(now);
  final yesterday = dayLabelOf(DateTime(now.year, now.month, now.day - 1));

  test('Home and detail use the same interim strain, trace and coverage',
      () async {
    await LocalDb.putDayResult(
      dayId: yesterday,
      algoVersion: kAlgoVersion,
      payloadJson: jsonEncode({
        'date': yesterday,
        'scalars': {'strain': 8.0, 'steps': 9999},
        'wear': {'worn_min': 1000, 'coverage_pct': 70},
      }),
      windowJson: '{}',
      finalized: true,
    );
    expect(await repo.getDayStrain(today), isEmpty);

    final ts = localDayStartSec(today)! + 120;
    final curve = [
      {'t': ts, 'v': 2.5},
    ];
    await LocalDb.putWakeDayFeatures(
      dayId: today,
      algoVersion: kAlgoVersion,
      payloadJson: jsonEncode({
        'steps': 321,
        'strain': 2.5,
        'strain_curve': curve,
        'wear': {'worn_min': 14, 'coverage_pct': 10},
      }),
    );
    await LocalDb.refreshComputeFreshness();

    final strain = await repo.getDayStrain(today);
    final home = await repo.getToday();
    expect(home['status']['activity_state'], 'ready');
    expect(home['daily']['strain']['value'], 2.5);
    expect(strain['date'], today);
    expect(strain['strain'], home['daily']['strain']['value']);
    expect(strain['steps'], 321);
    expect(strain['curve'], curve);

    final detail = await DayStrainData.load(repo, date: today);
    expect(dayLabelOf(detail.day!), today);
    expect(detail.strain, 2.5);
    expect(detail.curve[2], 2.5);
    expect(detail.wornMin, 14);
    expect(detail.coveragePct, 10);
    expect((await repo.getDayStrain(yesterday))['strain'], 8.0);
  });

  test('the stored result takes precedence over the same day interim result',
      () async {
    await LocalDb.putWakeDayFeatures(
      dayId: today,
      algoVersion: kAlgoVersion,
      payloadJson: jsonEncode({'strain': 2.5, 'steps': 321}),
    );
    await LocalDb.putDayResult(
      dayId: today,
      algoVersion: kAlgoVersion,
      payloadJson: jsonEncode({
        'scalars': {'strain': 5.0, 'steps': 4321},
      }),
      windowJson: '{}',
      finalized: true,
    );
    await LocalDb.refreshComputeFreshness();

    final home = await repo.getToday();
    final strain = await repo.getDayStrain(today);
    expect(home['daily']['strain']['value'], 5.0);
    expect(strain['strain'], home['daily']['strain']['value']);
    expect(strain['steps'], 4321);
  });

  test('a historical day with no result stays empty', () async {
    final strain = await repo.getDayStrain('2020-01-01');
    expect(strain, isEmpty);
  });

  test('an active cycle needs exact recorded time on both days', () async {
    const previousDate = '2026-08-13';
    const currentDate = '2026-08-14';
    const previousLoad = 2.0;
    await LocalDb.putMetricSeriesValue(previousDate, 'strain_load', previousLoad);
    await LocalDb.putMetricSeriesValue(previousDate, 'worn_min', 60);
    final db = await LocalDb.instance;
    final batch = db.batch();
    final start = localDayStartSec(currentDate)! + 8 * 3600;
    const seconds = 8 * 60;
    for (var i = 0; i < seconds; i++) {
      final ts = start + i;
      batch.insert('decoded_onehz', {
        'device_id': LocalDb.kPrimaryDeviceId,
        'ts_ms': ts * 1000,
        'rec_ts': ts,
        'counter': i,
        'hr': 150,
        'ax': 0.0,
        'ay': 0.0,
        'az': 1.0,
        'device_family': 'gen4',
      });
    }
    await batch.commit(noResult: true);

    final engine = DerivationEngine();
    const profile = Profile(ageYears: 35, sex: 'm', restingHrManual: 55);
    Future<Map<String, dynamic>> derive() async {
      expect(await engine.runDays(profile, {currentDate}), 1);
      final row = await LocalDb.dayResult(currentDate);
      final bundle = jsonDecode(row!['payload_json'] as String) as Map;
      return (bundle['scalars'] as Map).cast<String, dynamic>();
    }

    final withoutExactMinutes = await derive();
    expect(withoutExactMinutes['tst_min'], isNull);
    expect(withoutExactMinutes['strain_load'], greaterThan(0));
    expect(withoutExactMinutes['strain_recorded_min'], seconds / 60);
    expect(withoutExactMinutes['cycle_strain'], isNull);

    await LocalDb.putMetricSeriesValue(previousDate, 'strain_recorded_min', 1);
    final withExactMinutes = await derive();
    final load = (withExactMinutes['strain_load'] as num).toDouble();
    expect(withExactMinutes['strain'], withoutExactMinutes['strain']);
    expect(
      withExactMinutes['cycle_strain'],
      closeTo(
        whoopDayStrain(load: load + previousLoad, wornMin: seconds / 60 + 1),
        1e-9,
      ),
    );
  });
}
