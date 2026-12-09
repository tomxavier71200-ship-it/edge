// WHOOP-formulated nightly HRV: overlapping 5-min windows, wake removed, deep
// sleep and later night weighted up, abstaining on too little staged sleep.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/night_hrv.dart';
import 'package:openstrap_edge/compute/onehz_pipeline.dart';

const int _t0 = 1786700000;

/// One beat a second around 1000 ms with a breathing-like swing of [amp] ms
/// (period 4 beats): successive differences of ±amp, so RMSSD == amp.
({List<double> rr, List<double> ts}) _beats(List<(int secs, double amp)> parts) {
  final rr = <double>[], ts = <double>[];
  var i = 0;
  for (final (secs, amp) in parts) {
    for (var k = 0; k < secs; k++, i++) {
      const s = [0.0, 1.0, 0.0, -1.0];
      rr.add(1000 + amp * s[i % 4]);
      ts.add((_t0 + i) * 1000.0);
    }
  }
  return (rr: rr, ts: ts);
}

void main() {
  Map<String, dynamic> deriveNight(
    int sleepSec,
    int wakeSec, {
    bool hasRr = true,
    List<double> lnRmssdHistory = const [],
  }) {
    final n = sleepSec + wakeSec;
    final b = _beats([(sleepSec, 40), (wakeSec, 120)]);
    return deriveDayBundle(DayBundleInput(
      date: '2026-08-14',
      dayTsSec: const [],
      dayHr: const [],
      sleepTsSec: List.generate(n, (i) => _t0 + i),
      sleepHr: List.generate(n, (i) => i < sleepSec ? 62 : 51),
      sleepRrTsMs: hasRr ? b.ts : const [],
      sleepRrMs: hasRr ? b.rr : const [],
      sleepSkinTemp: const [],
      sleepJson: {'tst_sec': sleepSec, 'in_bed_sec': n},
      hypnoStages: List.generate(n, (i) => i < sleepSec ? 'light' : 'wake'),
      sleepOnsetSec: _t0,
      sleepOffsetSec: _t0 + n,
      profile: const {},
      lnRmssdHistory: lnRmssdHistory,
    ).toJson());
  }

  test('nightly HRV fallback excludes awake beats from the headline', () {
    final result = deriveNight(20 * 60, 40 * 60);
    final hrv = result['clinical']['rmssd_sleep_session'];
    expect(hrv['value'], closeTo(40, 1));
    expect(result['scalars']['rmssd'], closeTo(40, 1));
  });

  test('nocturnal RHR cannot take its lowest window from awake time', () {
    final result = deriveNight(40 * 60, 35 * 60);
    expect(result['scalars']['rhr_nocturnal'], closeTo(62, 0.01));
  });

  test('clinical lnRMSSD uses a measured current night or stays absent', () {
    final history = [for (final ms in [50, 60, 55, 75]) math.log(ms)];
    final measured = deriveNight(40 * 60, 35 * 60, lnRmssdHistory: history);
    final scored = measured['clinical']['readiness_lnrmssd']['value'] as Map;
    expect(scored['ln_rmssd_today'], closeTo(math.log(40), .03));
    expect(scored['rolling7_mean'],
        closeTo(history.reduce((a, b) => a + b) / history.length, 1e-6));

    final missing = deriveNight(
      40 * 60,
      35 * 60,
      hasRr: false,
      lnRmssdHistory: history,
    );
    final scalars = missing['scalars'] as Map;
    expect(scalars['rhr'], closeTo(62, .01));
    for (final key in [
      'rmssd',
      'ln_rmssd',
      'readiness',
      'readiness_early',
      'readiness_rough',
    ]) {
      expect(scalars[key], isNull, reason: key);
    }
    final clinical = missing['clinical']['readiness_lnrmssd'] as Map;
    expect(clinical['value'], '—');
    expect(clinical['note'], 'need_input:name=overnight_hrv');
  });

  test('explicit unobserved and unknown stage labels never count as sleep', () {
    final b = _beats([(7200, 40)]);
    for (final stage in ['unobserved', 'unknown', 'invalid']) {
      final m = weightedNightRmssd(b.rr, b.ts, startSec: _t0,
          endSec: _t0 + 7200, stages: List.filled(7200, stage));
      expect(m.present, isFalse, reason: stage);
    }
  });

  test('short awake intervals inside accepted windows do not raise sleep HRV', () {
    final b = _beats(List.generate(24, (i) => i.isEven ? (240, 40.0) : (60, 120.0)));
    final stages = List.generate(3600, (i) => i % 300 < 240 ? 'light' : 'wake');
    final m = weightedNightRmssd(b.rr, b.ts, startSec: _t0,
        endSec: _t0 + 3600, stages: stages);
    expect(m.present, isTrue);
    expect(m.value!, closeTo(40, 1));
  });

  test('wake windows are left out', () {
    final b = _beats([(3600, 40), (1800, 120)]);
    final stages = [
      for (var i = 0; i < 3600; i++) 'light',
      for (var i = 0; i < 1800; i++) 'wake',
    ];
    final m = weightedNightRmssd(b.rr, b.ts,
        startSec: _t0, endSec: _t0 + 5400, stages: stages);
    expect(m.present, isTrue);
    expect(m.value!, closeTo(40, 3));
  });

  test('deep sleep counts more than light', () {
    final b = _beats([(3600, 60), (3600, 30)]);
    final stages = [
      for (var i = 0; i < 3600; i++) 'deep',
      for (var i = 0; i < 3600; i++) 'light',
    ];
    final m = weightedNightRmssd(b.rr, b.ts,
        startSec: _t0, endSec: _t0 + 7200, stages: stages);
    expect(m.present, isTrue);
    // A plain mean would be 45; deep is weighted up.
    expect(m.value!, greaterThan(46));
    expect(m.value!, lessThan(60));
  });

  test('later in the night counts more', () {
    final b = _beats([(3600, 30), (3600, 60)]);
    final stages = [for (var i = 0; i < 7200; i++) 'light'];
    final m = weightedNightRmssd(b.rr, b.ts,
        startSec: _t0, endSec: _t0 + 7200, stages: stages);
    expect(m.value!, greaterThan(45));
  });

  test('too little staged sleep abstains', () {
    final b = _beats([(1200, 40)]);
    final m = weightedNightRmssd(b.rr, b.ts,
        startSec: _t0,
        endSec: _t0 + 1200,
        stages: [for (var i = 0; i < 1200; i++) 'light']);
    expect(m.present, isFalse);
  });

  test('an unstaged night abstains', () {
    final b = _beats([(7200, 40)]);
    final m = weightedNightRmssd(b.rr, b.ts,
        startSec: _t0, endSec: _t0 + 7200, stages: const []);
    expect(m.present, isFalse);
  });
}
