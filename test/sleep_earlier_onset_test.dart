import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/substrate.dart';

void main() {
  final midnight = DateTime(2026, 11, 28).millisecondsSinceEpoch ~/ 1000;

  PhysioDay stage({
    int headBpm = 63,
    bool walking = false,
    bool missingHr = false,
  }) {
    final ts = <int>[], hr = <int>[], steps = <int>[];
    final ax = <double>[], az = <double>[];
    var counter = 1000;
    for (var i = 0; i < 15 * 3600; i++) {
      final head = i >= 4 * 3600 && i < 6 * 3600;
      final main = i >= 6 * 3600 && i < 10 * 3600;
      ts.add(midnight + i);
      hr.add(
        head ? (missingHr && i >= 5 * 3600 ? 0 : headBpm) : (main ? 63 : 95),
      );
      // Early wrist motion changes the gravity delta without changing the
      // arm angle. The later, stationary portion qualifies on its own.
      ax.add(
        head ? (i.isEven ? .021 : -.021) : (main ? 0 : math.sin((i % 8) * .5)),
      );
      az.add(head || main ? 1 : math.cos((i % 8) * .5));
      if (head && walking && i % 5 == 0) counter++;
      steps.add(counter);
    }
    final n = ts.length;
    final sub = Substrate(
      tsSec: ts,
      hr: hr,
      ax: ax,
      ay: List.filled(n, 0.0),
      az: az,
      rrTsMs: const [],
      rrMs: const [],
      spo2Red: List.filled(n, 0),
      spo2Ir: List.filled(n, 0),
      skinTemp: List.filled(n, 0),
      skinContact: List.filled(n, 0),
      stepCount: steps,
    );
    return calendarDays(sub).single;
  }

  int onset(PhysioDay day) => day.sleep.window!.onsetMs! ~/ 1000 - midnight;

  test('sustained earlier wrist stillness and sleep-band HR recover onset', () {
    final day = stage();
    expect(day.sleepSource, 'auto_fallback');
    expect(
      onset(day),
      inInclusiveRange(3 * 3600 + 55 * 60, 4 * 3600 + 10 * 60),
    );
    final wake = day.sleep.window!.offsetMs! ~/ 1000 - midnight;
    expect(wake, inInclusiveRange(9 * 3600 + 50 * 60, 10 * 3600 + 10 * 60));
  });

  test(
    'higher pulse, walking, or absent pulse blocks earlier-onset rescue',
    () {
      for (final day in [
        stage(headBpm: 80),
        stage(walking: true),
        stage(missingHr: true),
      ]) {
        expect(day.sleepSource, 'auto');
        expect(onset(day), greaterThan(5 * 3600 + 55 * 60));
      }
    },
  );
}
