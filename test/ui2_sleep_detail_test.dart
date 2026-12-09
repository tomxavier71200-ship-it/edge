// The Sleep screen's judgement layer, below the fold.
//
// The goldens capture the top of the screen — the viewport is 1400 pt and the
// answer, the hypnogram and the stages fill it. Everything the screen actually
// DECIDES lives further down: which comparison verdict a measure earns, whether
// last night was extreme enough to mention, and whether there is enough history
// to say either. This pumps the whole page into a tall viewport and reads it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/screens/sleep_whoop.dart'
    show AsleepAwakeCard, OvernightHrCard, StageRangesCard;
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';

final _onset = DateTime(2026, 5, 19, 23, 7).millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> _night({
  int tst = 443,
  int deep = 85,
  bool elevated = false,
}) => {
      'duration_min': tst,
      'in_bed_min': 486,
      'awake_min': 20,
      'efficiency': .91,
      'onset_ts': _onset,
      'wake_ts': _onset + 486 * 60,
      'light_min': 170,
      'deep_min': deep,
      'rem_min': 95,
      'hypnogram': [
        {'t': _onset, 'stage': 'light'},
        {'t': _onset + 3600, 'stage': 'deep'},
        {'t': _onset + 7200, 'stage': 'rem'},
        {'t': _onset + 486 * 60, 'stage': 'awake'},
      ],
      'nocturnal': {
        'sleeping_hr_avg': 52,
        'sleeping_hr_min': 46,
        'vs_baseline_bpm': elevated ? 4.6 : 0.4,
        'elevated': elevated,
      },
    };

List<double> _flat(int n, double v) => List<double>.filled(n, v);

class _SleepRepository extends LocalRepository {
  static const day = '2026-05-20';
  Map<String, dynamic> night = const {};
  List<String> days = const [day];
  Future<Map<String, dynamic>> Function(String)? loadNight;

  @override
  Future<List<String>> availableDays() async => days;

  @override
  Future<Map<String, dynamic>> getToday() async => const {};

  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async =>
      loadNight == null ? night : loadNight!(date);

  @override
  Future<Map<String, dynamic>> getDayTimeline(String date) async => const {};

  @override
  Future<Map<String, dynamic>> getInsights() async => const {};

  @override
  Future<Map<String, dynamic>> getChart(
    String metric, {
    int? from,
    int? to,
    Set<String> signals = const {},
  }) async => const {};

  @override
  Future<List<Map<String, dynamic>>> sleepWindows({int days = 60}) async => [];
}

class _SleepCorrectionApp extends AppState {
  _SleepCorrectionApp(_SleepRepository repository, {this.edit, this.clear})
      : super.forTesting() {
    repo = repository;
  }

  final Future<void> Function(String, DateTime, DateTime)? edit;
  final Future<void> Function(String)? clear;

  @override
  Future<void> setSleepOverride(
    String date,
    DateTime onset,
    DateTime offset, {
    String source = 'manual',
  }) =>
      edit!(date, onset, offset);

  @override
  Future<void> clearSleepOverride(String date) => clear!(date);
}

Future<void> _pumpCorrection(WidgetTester t, _SleepCorrectionApp app) async {
  t.view.physicalSize = const Size(390 * 3, 5200 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  addTearDown(app.dispose);
  await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
    value: app,
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const SleepDetail(day: _SleepRepository.day),
    ),
  ));
  await t.pumpAndSettle();
}

Future<void> _changeManualTimes(WidgetTester t) async {
  await t.tap(find.text('Change the times'));
  await t.pumpAndSettle();
  for (final minute in ['42', '25']) {
    await t.tap(find.byTooltip('Switch to text input mode'));
    await t.pumpAndSettle();
    final inputs = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextFormField),
    );
    await t.enterText(inputs.last, minute);
    await t.tap(find.widgetWithText(TextButton, 'OK'));
    await t.pumpAndSettle();
  }
}

/// The whole page, in a viewport tall enough to build every section — a
/// `RenderFlex` overflow anywhere below the fold fails the pump.
Future<void> _pump(WidgetTester t, SleepData d,
    {double scale = 1, double width = 390}) async {
  t.view.physicalSize = Size(width * 3, 5200 * 3 * scale);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      home: SleepDetail(data: d),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('saved sleep appears in the open detail screen', (t) async {
    t.view.physicalSize = const Size(390 * 3, 5200 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final repo = _SleepRepository();
    final app = AppState.forTesting()..repo = repo;
    addTearDown(app.dispose);

    await t.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const SleepDetail(day: _SleepRepository.day),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('No night to show'), findsOneWidget);
    final state = t.state(find.byType(SleepDetail));

    repo.night = _night();
    app.bumpInsights();
    await t.pumpAndSettle();

    expect(find.text('No night to show'), findsNothing);
    expect(find.text('7:23'), findsWidgets);

    repo.night = _night(tst: 413);
    app.bumpInsights();
    await t.pumpAndSettle();

    expect(find.text('7:23'), findsNothing);
    expect(find.text('6:53'), findsWidgets);
    expect(t.state(find.byType(SleepDetail)), same(state));
  });

  testWidgets('selecting another day hides old sleep and supports retry', (t) async {
    const older = '2026-05-19';
    final oldNight = Completer<Map<String, dynamic>>();
    final repo = _SleepRepository()
      ..days = const [_SleepRepository.day, older]
      ..loadNight = (day) async =>
          day == older ? oldNight.future : _night();
    final app = AppState.forTesting()..repo = repo;
    addTearDown(app.dispose);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const SleepDetail(day: _SleepRepository.day),
      ),
    ));
    await t.pumpAndSettle();
    final overnight = find.byType(OvernightHrCard);
    final oldDuration = find.descendant(
      of: overnight,
      matching: find.text('7:23'),
    );
    expect(oldDuration, findsOneWidget);

    await t.tap(find.bySemanticsLabel('Previous day'));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(oldDuration, findsNothing);

    oldNight.completeError(StateError('Read interrupted'));
    await t.pumpAndSettle();
    expect(find.text('Sleep could not be loaded'), findsOneWidget);
    expect(oldDuration, findsNothing);

    repo.loadNight = (_) async => _night(tst: 326);
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(
      find.descendant(of: overnight, matching: find.text('5:26')),
      findsOneWidget,
    );
    expect(find.text('Sleep could not be loaded'), findsNothing);
  });

  testWidgets('a repeat sleep edit waits for the newest read of both times',
      (t) async {
    const older = '2026-05-19';
    const day = _SleepRepository.day;
    final before = {..._night(), 'sleep_source': 'manual'};
    final repo = _SleepRepository()
      ..days = const [day, older]
      ..night = before;
    final write = Completer<void>();
    final firstRead = Completer<Map<String, dynamic>>();
    final freshRead = Completer<Map<String, dynamic>>();
    var reads = 0;
    var olderReads = 0;
    final app = _SleepCorrectionApp(repo, edit: (date, onset, offset) {
      expect(date, day);
      expect(onset, DateTime(2026, 5, 19, 23, 42));
      expect(offset, DateTime(2026, 5, 20, 7, 25));
      repo.loadNight = (date) async {
        if (date == older) {
          olderReads++;
          return _night(tst: 326);
        }
        return ++reads == 1 ? firstRead.future : freshRead.future;
      };
      return write.future;
    });
    await _pumpCorrection(t, app);
    await _changeManualTimes(t);
    expect(find.text('Re-analysing the night…'), findsOneWidget);
    final changeTimes = find.widgetWithText(TextButton, 'Change the times');
    expect(t.widget<TextButton>(changeTimes).onPressed, isNull);
    expect(reads, 0);

    write.complete();
    await t.pumpAndSettle();
    expect(reads, 1);
    await t.tap(find.bySemanticsLabel('Previous day'), warnIfMissed: false);
    expect(olderReads, 0);
    app.bumpInsights();
    await t.pumpAndSettle();
    expect(reads, 2);

    firstRead.complete(before);
    await t.pumpAndSettle();
    expect(find.text('Re-analysing the night…'), findsOneWidget);
    freshRead.complete({
      ...before,
      'onset_ts': DateTime(2026, 5, 19, 23, 42).millisecondsSinceEpoch ~/ 1000,
      'wake_ts': DateTime(2026, 5, 20, 7, 25).millisecondsSinceEpoch ~/ 1000,
    });
    await t.pumpAndSettle();
    expect(find.text('Re-analysing the night…'), findsNothing);
    expect(find.text('That correction has not been applied'), findsNothing);
    expect(find.text('11:42 PM → 7:25 AM'), findsOneWidget);

    await t.tap(find.bySemanticsLabel('Previous day'));
    await t.pumpAndSettle();
    expect(olderReads, 1);
    expect(find.text('5:26'), findsWidgets);
  });

  testWidgets('retry verifies both sleep times after a failed correction read',
      (t) async {
    final repo = _SleepRepository()
      ..night = {..._night(), 'sleep_source': 'manual'};
    final app = _SleepCorrectionApp(repo, edit: (_, onset, offset) async {
      repo.night = {
        ...repo.night,
        'onset_ts': onset.millisecondsSinceEpoch ~/ 1000,
        'wake_ts': offset.millisecondsSinceEpoch ~/ 1000 + 1,
      };
      repo.loadNight = (_) async => throw StateError('Read interrupted');
    });
    await _pumpCorrection(t, app);
    await _changeManualTimes(t);
    expect(find.text('Sleep could not be loaded'), findsOneWidget);
    expect(find.text('That correction has not been applied'), findsNothing);

    repo.loadNight = null;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('That correction has not been applied'), findsOneWidget);
    expect(find.text('You set this window'), findsOneWidget);

    repo.night = {...repo.night, 'wake_ts': (repo.night['wake_ts'] as int) - 1};
    app.bumpInsights();
    await t.pumpAndSettle();
    expect(find.text('That correction has not been applied'), findsNothing);
  });

  testWidgets('undo rejection requires an automatic result', (t) async {
    final repo = _SleepRepository()
      ..night = {'has_sleep': false, 'sleep_source': 'rejected'};
    final app = _SleepCorrectionApp(repo, clear: (_) async {
      repo.night = {};
    });
    await _pumpCorrection(t, app);
    await t.tap(find.text('Undo — go back to automatic'));
    await t.pumpAndSettle();
    expect(find.text('That correction has not been applied'), findsOneWidget);

    repo.night = {'has_sleep': false, 'sleep_source': 'none'};
    app.bumpInsights();
    await t.pumpAndSettle();
    expect(find.text('No night to show'), findsOneWidget);
    expect(find.text('That correction has not been applied'), findsNothing);
  });

  testWidgets('sleep screen does not repeat performance as hours vs needed',
      (t) async {
    final noon = DateTime(2026, 10, 15, 12).millisecondsSinceEpoch ~/ 1000;
    await _pump(
      t,
      SleepData(
        day: '2026-10-15',
        days: const ['2026-10-16', '2026-10-15'],
        night: _night(tst: 348),
        nightNeed: const Metric(value: 573),
        need: const Metric(value: 480),
        trends: {
          'sleep_perf': [(t: noon, v: 77.0)],
        },
      ),
    );
    expect(find.text('77%'), findsOneWidget);
    expect(t.getTopLeft(find.text('77%')).dy,
        lessThan(t.getTopLeft(find.text('Total sleep')).dy));
    expect(find.text('61%'), findsWidgets);
  });

  test('every night uses the need stored on its preceding calendar day', () {
    int noon(String day) =>
        DateTime.parse('$day 12:00:00').millisecondsSinceEpoch ~/ 1000;
    final needs = [
      (t: noon('2026-10-14'), v: 573.0),
      (t: noon('2026-10-15'), v: 480.0),
    ];
    expect(SleepData.needForNight('2026-10-15', needs), 573,
        reason: 'the 15 October night must not use the need set on the 15th');
    expect(SleepData.needForNight('2026-10-16', needs), 480);
    expect(SleepData.needForNight('2026-10-14', needs), isNull);
  });

  testWidgets('a measure inside the middle half of your nights is typical',
      (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: _night(),
        tstHistory: [for (var i = 0; i < 20; i++) 400 + i * 5],
        deepHistory: _flat(20, 85),
        effHistory: _flat(20, 91),
      ),
    );
    expect(find.text('Time asleep'), findsOneWidget);
    expect(find.textContaining('Typical for you'), findsWidgets);
  });

  testWidgets('a short night is measured against the median, not the band edge',
      (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        // 60 minutes under a history that never moves.
        night: _night(tst: 340),
        tstHistory: _flat(20, 400),
      ),
    );
    expect(find.textContaining('1h 00m shorter than usual'), findsOneWidget);
  });

  testWidgets('an extreme night and an elevated sleeping heart rate are called '
      'out; nothing else is', (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: _night(deep: 120, elevated: true),
        tstHistory: _flat(20, 440),
        deepHistory: [for (var i = 0; i < 20; i++) 60 + i.toDouble()],
        effHistory: _flat(20, 91),
      ),
    );
    expect(find.text('Unusual on Wednesday, 20 May'), findsOneWidget);
    // SLP-13a — the Light/Deep split is unvalidated and flagged
    // `deep_low_confidence` all the way up, so ranking last night's deep
    // minutes against 20 other nights of the same split is not a claim we own.
    expect(find.text('Most deep sleep lately'), findsNothing);
    expect(find.textContaining('Deep sleep came to'), findsNothing);
    expect(find.text('Sleeping heart rate ran high'), findsOneWidget);
    // Detection against the user's own baseline is never a diagnosis, and the
    // card has to say so on the card.
    expect(find.textContaining('not a diagnosis'), findsOneWidget);
    expect(find.textContaining('Nothing stood out'), findsNothing);
  });

  testWidgets('a tie with the record is not an extreme', (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        // Stage minutes are whole minutes, so tying the lowest of the last 20
        // is ordinary. It used to print "less than any of your last 20 nights,
        // the lowest of which was 41m".
        night: _night(deep: 41),
        tstHistory: _flat(20, 443),
        deepHistory: [41, for (var i = 0; i < 19; i++) 60 + i.toDouble()],
        effHistory: _flat(20, 91),
      ),
    );
    expect(find.text('Least deep sleep lately'), findsNothing);
    expect(find.textContaining('Nothing stood out'), findsOneWidget);
  });

  // ── SLP-13: stage minutes are intervals, and the width is this night's ──
  //
  // The share column that used to be here is gone with the exact minutes it was
  // computed from — a percentage beside a range restores, on the same row, the
  // precision the range exists to retire.
  group('stage ranges', () {
    Map<String, dynamic> staged({double? conf}) => {
          ..._night(tst: 420, deep: 80),
          'light_min': 250,
          'rem_min': 90,
          'awake_min': 60,
          'stages_confidence': ?conf,
        };

    testWidgets(
        'the stage card shows WHOOP-style figures with the certainty note',
        (t) async {
      await _pump(t,
          SleepData(day: '2026-05-20', night: staged(), tstHistory: _flat(20, 420)));
      // The owner chose WHOOP's exact stage figures (2026-10-10) over the
      // range-only rows, on condition the card always says how certain wrist
      // staging is. The deep COMPARISON below keeps its range: no confidence
      // published => the widest interval, deep 80m, half-width 0.75x = 60m.
      expect(find.text('20m–2h 20m'), findsOneWidget);
      expect(find.text('1:20'), findsWidgets); // deep, as WHOOP prints it
      expect(find.textContaining('Stages are estimated from the wrist'),
          findsOneWidget);
    });

    testWidgets('a better-seen night gets a narrower range', (t) async {
      await _pump(
          t,
          SleepData(
              day: '2026-05-20',
              night: staged(conf: 0.6), // the segmenter's ceiling
              tstHistory: _flat(20, 420)));
      // Same 80 minutes, half-width 0.45x = 36m. Narrower than the 60m above,
      // from the night's own confidence rather than one published figure.
      // (The deep comparison; the stage card shows WHOOP's figure.)
      expect(find.text('44m–1h 56m'), findsOneWidget);
    });

    testWidgets('the deep comparison stops asserting a difference', (t) async {
      await _pump(
        t,
        SleepData(
          day: '2026-05-20',
          night: staged(),
          tstHistory: _flat(20, 420),
          // Every past night 70 minutes: a degenerate band that last night's 80
          // sits above. On the old scalar row that printed "10m more than
          // usual" — a confident difference between two numbers neither of
          // which is a count.
          deepHistory: _flat(20, 70),
        ),
      );
      expect(find.textContaining('more than usual'), findsNothing);
      expect(find.textContaining('Not far enough from usual to call'),
          findsOneWidget);
    });
  });

  testWidgets('an ordinary night says so rather than manufacturing a finding',
      (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: _night(),
        tstHistory: [for (var i = 0; i < 20; i++) 400 + i * 5],
        deepHistory: [for (var i = 0; i < 20; i++) 70 + i.toDouble()],
        effHistory: _flat(20, 91),
      ),
    );
    expect(find.textContaining('Nothing stood out'), findsOneWidget);
  });

  testWidgets('with no history the screen compares nothing and claims nothing',
      (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: _night(elevated: true),
        tstHistory: const [430, 465, 410],
      ),
    );
    // Too little history to compare against. The section stays, carrying the
    // COUNT — absent-but-expected says when it arrives — but it must not claim
    // a comparison it cannot make.
    expect(find.textContaining('3 of 7 nights so far'), findsOneWidget);
    expect(find.textContaining('Typical for you'), findsNothing);
    // The extremes need history; the nocturnal detection carries its own
    // baseline, so the section is present for that alone.
    expect(find.text('Your shortest night lately'), findsNothing);
    expect(find.text('Sleeping heart rate ran high'), findsOneWidget);
  });

  for (final scale in const [2.0, 3.1]) {
    testWidgets('every section survives ${scale}x text', (t) async {
      await _pump(
        t,
        SleepData(
          day: '2026-05-20',
          night: _night(deep: 120, elevated: true),
          timeline: {
            'hr': [
              for (var i = 0; i < 60; i++)
                {'t': _onset + i * 480, 'v': 52 + (i % 11) - 5},
            ],
          },
          need: const Metric(
              value: 462, unit: 'min', confidence: .7, tier: MetricTier.estimate),
          bedtime: const Metric(
              value: 1360, confidence: .7, tier: MetricTier.estimate),
          tstHistory: _flat(20, 440),
          deepHistory: [for (var i = 0; i < 20; i++) 60 + i.toDouble()],
          effHistory: _flat(20, 91),
          onsetHistory: [
            for (var i = 0; i < 20; i++) _onset - (i + 1) * 86400 - 900,
          ],
        ),
        scale: scale,
      );
      expect(find.text('Unusual on Wednesday, 20 May'), findsOneWidget);
    });
  }

  // ── SLP-01 · a hole in the record is not sleep ────────────────────────────

  test('an unobserved stretch is not light sleep', () {
    // First half of the window never recorded, second half deep. The old
    // `_ => SleepStage.light` catch-all turned the whole first half into light
    // sleep, so a band that dropped four hours drew — and read — as a night.
    final st = SleepData(night: {
      ..._night(),
      'hypnogram': [
        {'t': _onset, 'stage': 'unobserved'},
        {'t': _onset + 243 * 60, 'stage': 'deep'},
        {'t': _onset + 486 * 60, 'stage': 'deep'},
      ],
    }).stages;
    expect(st.first, isNull);
    expect(st.last, SleepStage.deep);
    // Nothing in the hole became a stage, and nothing outside it became a hole.
    expect(st.where((s) => s == null).length, closeTo(st.length / 2, 4));
    expect(st.contains(SleepStage.light), isFalse);
  });

  testWidgets('a recorded gap is visible and excluded from stage shares',
      (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: {..._night(tst: 360), 'rem_min': 105, 'efficiency': 360 / 380},
        tstHistory: _flat(20, 440),
        unobservedMin: 106, // 486 in bed, 380 watched
      ),
    );
    expect(find.text('WATCHED'), findsOneWidget);
    expect(find.text('6h 20m'), findsOneWidget);
    expect(find.textContaining('is not a measurement'), findsOneWidget);
    final efficiency = t.widget<AsleepAwakeCard>(find.byType(AsleepAwakeCard));
    expect(efficiency.efficiency, closeTo(360 / 380 * 100, 1e-8));
    expect(efficiency.awakeSpans, isEmpty);

    expect(find.text('RECORDED TIME IN BED'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(StageRangesCard),
        matching: find.text('45%'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a fully observed night keeps the original summary totals',
      (t) async {
    await _pump(t, SleepData(day: '2026-05-20', night: _night()));
    expect(find.text('WATCHED'), findsNothing);
    expect(find.text('Total sleep'), findsOneWidget);
    expect(find.text('IN BED'), findsOneWidget);
    expect(find.text('ASLEEP OF THAT'), findsOneWidget);
  });

  for (final skin in [Skin.carbon, Skin.whoop]) {
    testWidgets('${skin.label} Sleep keeps the build 92 layout', (t) async {
      final original = P.skin;
      P.skin = skin;
      addTearDown(() => P.skin = original);
      final noon = DateTime(2026, 5, 20, 12).millisecondsSinceEpoch ~/ 1000;
      await _pump(
        t,
        SleepData(
          day: '2026-05-20',
          night: _night(),
          trends: {'sleep_perf': [(t: noon, v: 77.0)]},
        ),
        scale: 3.1,
        width: 320,
      );
      expect(find.text('77%'), findsOneWidget);
      final dial = find.byType(HeroDial);
      expect(t.widget<HeroDial>(dial).size, 280);
      expect(
        find.ancestor(of: dial, matching: find.byType(Surface)),
        findsNothing,
      );
      final factors = find.byType(BandRow).first;
      final night = find.text("Last Night's Sleep");
      final heartRate = find.byType(OvernightHrCard);
      final stages = find.byType(StageRangesCard);
      final week = find.byType(WeekTrendCard);
      expect(t.getTopLeft(factors).dy, greaterThan(t.getBottomLeft(dial).dy));
      expect(t.getTopLeft(night).dy, greaterThan(t.getBottomLeft(factors).dy));
      expect(t.getTopLeft(heartRate).dy, greaterThan(t.getBottomLeft(night).dy));
      expect(t.getTopLeft(stages).dy, greaterThan(t.getBottomLeft(heartRate).dy));
      expect(t.getTopLeft(week.first).dy,
          greaterThan(t.getBottomLeft(stages).dy));

      final details = find.text('The night');
      final timeline = find.text('Through the night');
      final correction = find.text('Set the times myself');
      final naps = find.text('Naps');
      if (skin == Skin.whoop) {
        expect(details, findsNothing);
        expect(timeline, findsNothing);
        expect(correction, findsNothing);
        expect(naps, findsNothing);
      } else {
        expect(t.getTopLeft(details).dy,
            greaterThan(t.getBottomLeft(week.last).dy));
        expect(t.getTopLeft(timeline).dy,
            greaterThan(t.getBottomLeft(details).dy));
        expect(t.getTopLeft(correction).dy,
            greaterThan(t.getBottomLeft(timeline).dy));
        expect(t.getTopLeft(naps).dy,
            greaterThan(t.getBottomLeft(correction).dy));
      }
    });
  }

  // ── SLP-02 · settling time, forced windows only ───────────────────────────

  testWidgets('sleep-onset latency is banded, and only on your own window',
      (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: {..._night(), 'sleep_source': 'manual'},
        solMin: 37,
      ),
    );
    expect(find.textContaining('30–45 minutes'), findsOneWidget);
    // Never a single minute: the stager sees a wrist.
    expect(find.textContaining('37 minutes'), findsNothing);
  });

  testWidgets('an auto window never claims a settling time', (t) async {
    await _pump(
      t,
      SleepData(day: '2026-05-20', night: _night(), solMin: 37),
    );
    expect(find.textContaining('to asleep'), findsNothing);
  });

  // ── SLP-03 · the shape of the night ───────────────────────────────────────

  testWidgets('wake-ups are a floor with the threshold stated', (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: _night(),
        awakenings: 3,
        longestSleepMin: 162,
      ),
    );
    expect(find.textContaining('At least 3 wake-ups of 5 minutes or more'),
        findsOneWidget);
    expect(find.textContaining('invisible to a wrist'), findsOneWidget);
    expect(
        find.textContaining('Longest unbroken stretch 2h 42m'), findsOneWidget);
  });

  testWidgets('tonight is one takeaway, not six numbers', (t) async {
    await _pump(
      t,
      SleepData(
        day: '2026-05-20',
        night: _night(),
        need: const Metric(
            value: 462, unit: 'min', confidence: .7, tier: MetricTier.estimate),
        debt: const Metric(
            value: 22, unit: 'min', confidence: .7, tier: MetricTier.estimate),
        bedtime:
            const Metric(value: 1360, confidence: .7, tier: MetricTier.estimate),
      ),
    );
    expect(find.text('lights out'), findsOneWidget);
    expect(find.textContaining('Your need is 7h 42m'), findsOneWidget);
    expect(find.textContaining('22m down'), findsOneWidget);
  });
}
