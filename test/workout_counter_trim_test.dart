import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/substrate.dart';

const _start = 1793000000;

Substrate _recording({
  bool reset = false,
  bool wrap = false,
  bool sparse = false,
}) {
  const n = 20 * 60;
  var counter = wrap ? 65500 : 20000;
  final ts = <int>[], steps = <int>[];
  for (var i = 0; i < n; i++) {
    if (reset && i == 30) counter = 0;
    if (wrap && i < 3 * 60) counter = (counter + 1) % 65536;
    if (sparse && i % 60 != 0) continue;
    ts.add(_start + i);
    steps.add(counter);
  }
  final count = ts.length;
  return Substrate(
    tsSec: ts,
    hr: List.filled(count, 140),
    rrTsMs: const [],
    rrMs: const [],
    ax: List.filled(count, 0),
    ay: List.filled(count, 0),
    az: List.filled(count, 1),
    spo2Red: List.filled(count, 0),
    spo2Ir: List.filled(count, 0),
    skinTemp: List.filled(count, 0),
    skinContact: List.filled(count, 0),
    stepCount: steps,
  );
}

Substrate _cyclingBetweenWalks({
  required int start,
  required int end,
  required int rideStart,
  required int rideEnd,
  bool separatePulseAndSteps = false,
}) {
  final ts = <int>[], hr = <int>[], steps = <int>[];
  final motion = <double>[];
  var counter = 0;
  for (var t = start; t < end; t++) {
    final cycling = t >= rideStart && t < rideEnd;
    if (!cycling) counter++;
    // A missing counter for one minute also prevents the all-cadence fallback.
    final missingCadence =
        cycling && t >= rideStart + 5 * 60 && t < rideStart + 6 * 60;
    final stepPresent =
        !separatePulseAndSteps || !cycling || (!missingCadence && t % 60 < 2);
    ts.add(t);
    steps.add(stepPresent ? counter : -1);
    hr.add(cycling ? (separatePulseAndSteps && stepPresent ? 0 : 145) : 102);
    motion.add(cycling || t.isEven ? 0 : .4);
  }
  final n = ts.length;
  return Substrate(
    tsSec: ts,
    hr: hr,
    rrTsMs: const [],
    rrMs: const [],
    ax: motion,
    ay: List.filled(n, 0),
    az: List.filled(n, 1),
    spo2Red: List.filled(n, 0),
    spo2Ir: List.filled(n, 0),
    skinTemp: List.filled(n, 0),
    skinContact: List.filled(n, 0),
    stepCount: steps,
  );
}

void main() {
  const bout = ana.DetectedWorkout(
    startSec: _start,
    endSec: _start + 20 * 60,
    avgBpm: 140,
    peakBpm: 140,
    durationMin: 20,
  );

  test('a counter reset does not shorten a workout by a fictitious walk', () {
    final trimmed = DerivationEngine.trimWorkoutGaitEdges(
      _recording(reset: true),
      bout,
    );
    expect(trimmed.startSec, bout.startSec);
    expect(trimmed.endSec, bout.endSec);
    expect(trimmed.durationMin, 20);
  });

  test('a genuine counter wrap still permits walking-edge trimming', () {
    final trimmed = DerivationEngine.trimWorkoutGaitEdges(
      _recording(wrap: true),
      bout,
    );
    expect(trimmed.startSec, _start + 3 * 60);
    expect(trimmed.endSec, bout.endSec);
    expect(trimmed.durationMin, 17);
  });

  test('one counter sample per minute supplies no walking cadence', () {
    final trimmed = DerivationEngine.trimWorkoutGaitEdges(
      _recording(sparse: true),
      bout,
    );
    expect(trimmed.startSec, bout.startSec);
    expect(trimmed.endSec, bout.endSec);
  });

  test('valid pulse counts in cycling minutes with incomplete step data', () {
    const start = _start - _start % 60;
    const end = start + 20 * 60;
    const rideStart = start + 4 * 60;
    const rideEnd = end - 4 * 60;
    final trimmed = DerivationEngine.trimWorkoutGaitEdges(
      _cyclingBetweenWalks(
        start: start,
        end: end,
        rideStart: rideStart,
        rideEnd: rideEnd,
        separatePulseAndSteps: true,
      ),
      const ana.DetectedWorkout(
        startSec: start,
        endSec: end,
        avgBpm: 128,
        peakBpm: 145,
        durationMin: 20,
      ),
      restingBpm: 57,
      maxBpm: 190,
    );
    expect(trimmed.startSec, rideStart);
    expect(trimmed.endSec, rideEnd);
    expect(trimmed.avgBpm, 145);
  });

  test('a partial minute cannot stand in for the ten-minute trim minimum', () {
    const base = _start - _start % 60;
    const start = base + 31;
    const rideEnd = base + 10 * 60;
    const end = base + 15 * 60;
    final trimmed = DerivationEngine.trimWorkoutGaitEdges(
      _cyclingBetweenWalks(
        start: start,
        end: end,
        rideStart: start,
        rideEnd: rideEnd,
      ),
      const ana.DetectedWorkout(
        startSec: start,
        endSec: end,
        avgBpm: 130,
        peakBpm: 145,
        durationMin: 14,
      ),
      restingBpm: 57,
      maxBpm: 190,
    );
    expect(trimmed.startSec, start);
    expect(trimmed.endSec, end);
  });

  test(
    'the shared delta guard distinguishes a wrap from an ambiguous reset',
    () {
      expect(
        boundedStepCounterDelta(
          previous: 65535,
          current: 1,
          gapSec: 1,
          modulus: 65536,
        ),
        2,
      );
      expect(
        boundedStepCounterDelta(
          previous: 20000,
          current: 0,
          gapSec: 1,
          modulus: 65536,
        ),
        isNull,
      );
    },
  );
}
