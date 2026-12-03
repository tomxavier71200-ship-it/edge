// DAY STRAIN — when the day's effort actually happened.
//
// `getDayStrain` was fully implemented and called by nothing. Everything drawn
// here was already computed and persisted: `series.strain_curve` (one point per
// WAKE MINUTE), the zone minutes, and `max_hr_used` — the ceiling the pipeline
// actually integrated against, printed rather than laundered into the score.
//
// The daily score and recording coverage give context for the effort trace.
// Two days can land on the same number with completely different shapes.
//
// What this screen deliberately does NOT draw:
//   * CTL/ATL/TSB. That is a fortnight of history and it already has a card one
//     tap away on the Workout tab. A day screen repeating it is noise.
//   * the resting heart rate TRIMP was anchored on. `getDayHeart`'s
//     `resting_hr` is now that same nocturnal number (`scalars.rhr` no longer
//     falls back to daytime HR), so it COULD be printed — it just does not earn
//     a line on a day screen whose subject is the curve. Naming the input in a
//     sentence is enough.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../models/metric.dart' show whyFromNote;
import '../screens/home_screen.dart'
    show ChartPoint, go, repoOf;
import '../screens/day_steps.dart' show DayStepsDetail;
import '../screens/day_timeline.dart' show DayTimelineScreen;
import '../screens/detail_trends.dart';
import '../screens/home_sections.dart' show kBaselineMin;
import '../screens/metric_detail.dart' show dayCenter, detailScaffold;
import '../screens/more_screen.dart' show DoorRow;
import '../ui2.dart';
import 'catalogue.dart' show zonesWhy;
import 'zones.dart' show ZonesDetail;

/// Below this the day is not comparable to a full one and the screen says so.
/// Wear coverage is a percentage of the whole day, so a normal night off the
/// wrist already costs ~30 points — this is "most of the waking day", not
/// "nearly all of it".
const _lowCoveragePct = 60;

/// The trace, the score, and everything needed to say what the score is made
/// of. Every field is nullable: a day the band never saw renders its absence.
class DayStrainData {
  /// The local day the score and trace came from. The latest stored score can
  /// predate today's request even when its minute-level trace was pruned.
  final DateTime? day;

  /// One slot per minute of [day], null where nothing was recorded. A compacted
  /// curve under a 00:00–24:00 axis draws a sync gap as though it were measured.
  final List<double?> curve;

  final double? strain;

  /// Five zone minutes, or null when the day banked no split.
  final List<int>? zoneMin;

  /// The HR ceiling the pipeline integrated against — `max_hr_used`, the same
  /// number the maths saw.
  final num? maxHrUsed;

  /// TS-04 — which anchors THIS day's zone bars were binned on: 'karvonen'
  /// (observed ceiling + measured resting HR), 'observed' (measured ceiling
  /// only) or 'tanaka' (the age estimate). The bar's footnote states what the
  /// bar IS, rather than what it usually is.
  final String? zoneSource;
  final num? zoneMaxHr;

  final int? peakHr, wornMin, coveragePct;

  /// WHY the day has no strain, as the bundle said it — never a sentence
  /// written on this screen. Null means nothing came back with the absence, and
  /// the screen then says exactly that.
  final String? note;

  /// Today's strain target band from the coach (`coach.strain_target`), or
  /// null — only ever today's, and only when the coach produced one.
  final (double, double)? target;

  /// Stored series for the contributors and the weekly trends.
  final Map<String, List<ChartPoint>> trends;

  /// The last 31 days' heart-rate zone minutes (date → [z1..z5]) and
  /// strength-workout minutes (date → minutes; a day with none is absent),
  /// for WHOOP's zone and strength rows and weekly charts.
  final Map<String, List<double?>> zoneHistory;
  final Map<String, double> strengthMin;

  const DayStrainData({
    this.zoneHistory = const {},
    this.strengthMin = const {},
    this.target,
    this.trends = const {},
    this.day,
    this.curve = const [],
    this.strain,
    this.zoneMin,
    this.maxHrUsed,
    this.zoneSource,
    this.zoneMaxHr,
    this.peakHr,
    this.wornMin,
    this.coveragePct,
    this.note,
  });

  bool get hasCurve => curve.any((v) => v != null);

  /// [date] is a `YYYY-MM-DD` to open (Home's day switcher); null is today.
  static Future<DayStrainData> load(LocalRepository repo, {String? date}) async {
    final asked = date ?? todayLabel();
    final s = await repo.getDayStrain(asked);
    if (s.isEmpty) return DayStrainData(day: DateTime.tryParse(asked));

    final pts = <(int, double)>[
      for (final e in (s['curve'] as List? ?? const []))
        if (e is Map && e['t'] is num && e['v'] is num)
          ((e['t'] as num).toInt(), (e['v'] as num).toDouble()),
    ];

    final storedDate = s['date'];
    var day = storedDate is String ? DateTime.tryParse(storedDate) : null;
    var grid = const <double?>[];
    if (pts.isNotEmpty) {
      final first =
          DateTime.fromMillisecondsSinceEpoch(pts.first.$1 * 1000);
      day ??= DateTime(first.year, first.month, first.day);
      final dayStart = day.millisecondsSinceEpoch ~/ 1000;
      final out = List<double?>.filled(1440, null);
      for (final p in pts) {
        final i = (p.$1 - dayStart) ~/ 60;
        if (i >= 0 && i < 1440) out[i] = p.$2;
      }
      grid = out;
    }
    day ??= DateTime.tryParse(asked);

    // Wear for THE DAY THE CURVE CAME FROM, not the day we asked for — both
    // reads fall back the same way, so asking for the resolved label is what
    // keeps the coverage figure and the trace describing one day.
    //
    // Read even when there is NO curve, which it did not used to be. Whether
    // the band saw the day is what decides if "wear the band through the day"
    // is an instruction or an insult, and a day with no strain is exactly the
    // day that question gets asked on.
    Map<String, dynamic> wear = const {};
    try {
      wear = await repo.getDayWear(day == null ? asked : dayLabelOf(day));
    } catch (_) {
      wear = const {};
    }

    final z = s['zones'];
    final zoneMin = z is Map &&
            [for (var i = 1; i <= 5; i++) z['z$i']].every((v) => v is num)
        ? [for (var i = 1; i <= 5; i++) (z['z$i'] as num).toInt()]
        : null;

    final hr = s['hr'];

    // The target is about TODAY; a curve that fell back to yesterday gets none.
    (double, double)? target;
    if (day != null && dayLabelOf(day) == asked && asked == todayLabel()) {
      try {
        final coach = (await repo.getToday())['coach'];
        final t = coach is Map ? coach['strain_target'] : null;
        if (t is Map && t['low'] is num && t['high'] is num) {
          target = ((t['low'] as num).toDouble(), (t['high'] as num).toDouble());
        }
      } catch (_) {}
    }
    Map<String, dynamic> hist = const {};
    try {
      hist = await repo.getStrainHistory(31);
    } catch (_) {}
    final zh = hist['zones'], sm = hist['strength_min'];
    return DayStrainData(
      zoneHistory: zh is Map
          ? {
              for (final e in zh.entries)
                e.key as String: [
                  for (final v in (e.value as List)) (v as num?)?.toDouble(),
                ],
            }
          : const {},
      strengthMin: sm is Map
          ? {
              for (final e in sm.entries)
                e.key as String: (e.value as num).toDouble(),
            }
          : const {},
      target: target,
      trends: await loadTrendSeries(
          repo, const ['strain', 'steps', 'calories', 'active_min']),
      day: day,
      curve: grid,
      strain: (s['strain'] as num?)?.toDouble(),
      zoneMin: zoneMin,
      maxHrUsed: s['max_hr_used'] as num?,
      zoneSource: s['zone_source'] as String?,
      zoneMaxHr: s['zone_max_hr'] as num?,
      peakHr: hr is Map ? (hr['max'] as num?)?.toInt() : null,
      wornMin: (wear['worn_min'] as num?)?.toInt(),
      coveragePct: (wear['coverage_pct'] as num?)?.toInt(),
      // The headline absence's reason, at the top level of the payload — the
      // same string as `absent.strain`.
      note: s['note'] as String?,
    );
  }
}


class DayStrainDetail extends StatefulWidget {
  /// Preloaded, for goldens. Null means read the repo on open.
  final DayStrainData? data;

  /// The day to open, `YYYY-MM-DD`; null is today.
  final String? day;
  const DayStrainDetail({super.key, this.data, this.day});

  @override
  State<DayStrainDetail> createState() => _DayStrainDetailState();
}

class _DayStrainDetailState extends State<DayStrainDetail> with RevisionReload {
  DayStrainData? _d;
  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    if (widget.data != null) {
      _d = widget.data;
      _loading = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  bool get revisionReloads => widget.data == null;

  @override
  void reload() => _load();

  Future<void> _load() async {
    if (!mounted) return;
    final token = beginRead(#strain);
    final repo = repoOf(context);
    if (repo == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final d = await DayStrainData.load(repo, date: widget.day);
      if (stillNewest(#strain, token)) {
        setState(() => (_d = d, _loading = false, _loadFailed = false));
      }
    } catch (_) {
      if (stillNewest(#strain, token)) {
        setState(() => (_loading = false, _loadFailed = true));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = _d ?? const DayStrainData();
    final day = d.day ?? DateTime.tryParse(widget.day ?? '') ?? DateTime.now();
    final dayId = dayLabelOf(day);
    final isToday = dayId == todayLabel();

    return detailScaffold(
      c,
      l?.dayStrainTitle ?? 'Day strain',
      info: kInfoStrain,
      [
        if (_loading && _d == null) ...[
          const SizedBox(height: S.x8),
          const Center(child: CircularProgressIndicator()),
        ] else if (_loadFailed && _d == null) ...[
          const SizedBox(height: S.x3),
          StatusCard(
            'Could not load strain',
            'Try reading the saved activity for this day again.',
            fix: l?.homeTryAgain ?? 'Try again',
            icon: LucideIcons.databaseZap,
            onFix: () {
              setState(() => (_loading = true, _loadFailed = false));
              _load();
            },
          ),
        ] else ...[
          if (d.strain != null) _hero(p, l, d) else _missingScore(l, d),
          if (!Look.whoop) ...[
            const SizedBox(height: S.x3),
            _workouts(c, dayId),
            const SizedBox(height: S.x3),
            ..._trace(p, l, d),
          ],
          if (_rows(c, d, day) case final rows when rows.isNotEmpty)
            _recordedEffort(rows, isToday: isToday),
          ?_targetCard(p, d),
          ..._weekly(c, p, d, isToday: isToday),
          if (Look.whoop) ...[
            if (d.strain != null && d.coveragePct != null) ...[
              const SizedBox(height: S.x3),
              _coverage(p, l, d.coveragePct!),
            ],
            const SizedBox(height: S.x3),
            _workouts(c, dayId),
            const SizedBox(height: S.x3),
            ..._trace(p, l, d),
          ] else ...[
            ..._zones(p, l, d),
            Section(l?.dayStrainInputsSection ?? 'What this is made of',
                _inputs(p, l, d)),
          ],
        ],
      ],
      center: isToday
          ? dayCenter(dayId, const [], (_) {})
          : Center(
              child: Text(
                MaterialLocalizations.of(c).formatShortDate(day),
                textAlign: TextAlign.center,
                style: F.label.copyWith(color: p.ink),
              ),
            ),
    );
  }

  Widget _workouts(BuildContext c, String dayId) => DoorRow(
        LucideIcons.list,
        C.strain,
        'Workouts and day timeline',
        'See individual activities on this date.',
        onTap: () => go(c, DayTimelineScreen(day: dayId)),
      );

  Widget _recordedEffort(List<Contributor> rows, {required bool isToday}) {
    final card = ContributorsCard(
      rows: rows,
      footer: rows.any((row) => row.average != null)
          ? (Look.whoop && isToday
              ? 'Today vs. last 30 days'
              : 'Compared with the prior 30 days')
          : null,
    );
    if (Look.whoop) {
      return Padding(
        padding: const EdgeInsets.only(bottom: S.x3),
        child: card,
      );
    }
    return Section('Recorded effort', card);
  }

  // ── the gauge: the day's number against its own ceiling and today's target ─
  Widget _hero(P p, AppLocalizations? l, DayStrainData d) {
    final s = d.strain!;
    final tg = d.target;
    final coverage = d.coveragePct;
    final dial = RingHero(
      tag: RingHero.of('strain'),
      child: HeroDial(
        value: s / 21,
        color: C.strain,
        number: (t) => (s * t).toStringAsFixed(1),
        label: Look.whoop ? 'Strain' : 'All-day effort',
        band: tg == null ? null : (tg.$1 / 21, tg.$2 / 21),
        size: Look.whoop ? 280 : 202,
      ),
    );
    if (Look.whoop) {
      return Padding(
        padding: const EdgeInsets.only(top: S.x4, bottom: S.x5),
        child: Center(child: dial),
      );
    }
    return Surface(
      color: Color.alphaBlend(p.on(C.strain).withValues(alpha: .08), p.card),
      child: Column(children: [
        dial,
        Text(
          '0–21 scale',
          textAlign: TextAlign.center,
          style: F.cap.copyWith(color: p.ink2),
        ),
        if (coverage != null) ...[
          const SizedBox(height: S.x3),
          Divider(height: 1, color: p.line),
          const SizedBox(height: S.x3),
          _coverage(p, l, coverage),
        ],
      ]),
    );
  }

  Widget _coverage(P p, AppLocalizations? l, int coverage) => Column(
        children: [
          Text(
            l?.dayStrainLowCoverageTitle(coverage) ??
                'The band saw $coverage% of this day',
            textAlign: TextAlign.center,
            style: F.label.copyWith(color: p.ink),
          ),
          if (coverage < _lowCoveragePct) ...[
            const SizedBox(height: S.x1),
            Text(
              'This score reflects recorded time. Gaps can hide effort.',
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: p.ink2),
            ),
          ],
        ],
      );

  /// The recorded day's values against the person's own 30 days before it.
  /// A day without a zone split has no zone rows rather than zeros.
  List<Contributor> _rows(BuildContext c, DayStrainData d, DateTime day) {
    final dayL = dayLabelOf(day);
    final fromL = dayLabelOf(DateTime(day.year, day.month, day.day - 30));
    double? part(List<double?>? z, int a, int b) {
      if (z == null) return null;
      double? s;
      for (var i = a; i <= b && i < z.length; i++) {
        if (z[i] != null) s = (s ?? 0) + z[i]!;
      }
      return s;
    }

    final prior = [
      for (final e in d.zoneHistory.entries)
        if (e.key.compareTo(fromL) >= 0 && e.key.compareTo(dayL) < 0) e,
    ];
    double? avg(Iterable<double?> xs) {
      final l = [for (final x in xs) ?x];
      return l.length < kBaselineMin ? null : l.reduce((a, b) => a + b) / l.length;
    }

    Contributor row(
      IconData icon,
      String label,
      double v,
      double? a, {
      String Function(double) format = hmOfMin,
      VoidCallback? onTap,
    }) {
      final dir = a == null || (v - a).abs() < .5 ? 0 : (v > a ? 1 : -1);
      return Contributor(icon, label, format(v),
          average: a == null ? null : format(a),
          direction: dir,
          good: dir == 0 ? null : dir > 0,
          onTap: onTap);
    }

    final today = d.zoneHistory[dayL];
    final z13 = part(today, 0, 2), z45 = part(today, 3, 4);
    final steps = todayVsAvg(d.trends['steps'] ?? const [], day);
    return [
      if (z13 != null)
        row(LucideIcons.heartPulse, 'Heart rate zones 1–3', z13,
            avg([for (final e in prior) part(e.value, 0, 2)])),
      if (z45 != null)
        row(LucideIcons.heart, 'Heart rate zones 4–5', z45,
            avg([for (final e in prior) part(e.value, 3, 4)])),
      // Strength time is logged workouts: a worn day with none logged is a
      // real 0:00, the way WHOOP shows it. No zone split, no row.
      if (today != null)
        row(LucideIcons.dumbbell, 'Strength activity time',
            d.strengthMin[dayL] ?? 0,
            avg([
              for (final e in prior) d.strengthMin[e.key] ?? 0,
            ])),
      if (steps.today case final value?)
        row(
          LucideIcons.footprints, 'Steps', value, steps.avg,
          format: (v) => trendFormat('steps', v),
          onTap: () => go(c, DayStepsDetail(day: dayL)),
        ),
    ];
  }

  /// Today's strain target as WHOOP's coaching card under the rows. Null
  /// without a target (only ever today's, and only when the coach made one).
  Widget? _targetCard(P p, DayStrainData d) {
    final tg = d.target, s = d.strain;
    if (tg == null || s == null) return null;
    final lo = tg.$1.toStringAsFixed(1), hi = tg.$2.toStringAsFixed(1);
    final line = s < tg.$1
        ? 'Aim for a strain of $lo–$hi today. You are at '
            '${s.toStringAsFixed(1)}, ${(tg.$1 - s).toStringAsFixed(1)} to go.'
        : s > tg.$2
            ? 'You are above today\'s target of $lo–$hi. Take it easier for '
                'the rest of the day.'
            : 'You are in today\'s target range of $lo–$hi.';
    return Padding(
      padding: EdgeInsets.only(top: Look.whoop ? 0 : S.x3, bottom: S.x3),
      child: Surface(
        child: Text(line, style: F.head.copyWith(color: p.ink)),
      ),
    );
  }

  /// WHOOP's weekly strain charts: strain, zones 1–3 and 4–5 stacked by
  /// zone, steps, calories and strength time. A day with no value draws
  /// nothing.
  List<Widget> _weekly(BuildContext c, P p, DayStrainData d,
      {required bool isToday}) {
    final days = lastWeekDays();
    List<double?> zone(int i) => [
          for (final dd in days) () {
            final z = d.zoneHistory[dayLabelOf(dd)];
            return z == null || i >= z.length ? null : z[i];
          }(),
        ];
    final blue = p.on(C.strain);
    final strengthWeek = [
      for (final dd in days)
        d.zoneHistory.containsKey(dayLabelOf(dd))
            ? (d.strengthMin[dayLabelOf(dd)] ?? 0)
            : null,
    ];
    final cards = <Widget>[
      ...weeklyTrendCards(c, d.trends, const ['strain']),
      if (d.zoneHistory.isNotEmpty) ...[
        WeekTrendCard(
          title: 'HR zones 1–3',
          days: days,
          kind: TrendKind.stacked,
          values: zone(0),
          values2: zone(1),
          values3: zone(2),
          colorOf: (_) => C.n300,
          color2: C.blue,
          color3: C.teal,
          format: hmOfMin,
          legend: const [
            ('Zone 1', C.n300),
            ('Zone 2', C.blue),
            ('Zone 3', C.teal),
          ],
        ),
        const SizedBox(height: S.x3),
        WeekTrendCard(
          title: 'HR zones 4–5',
          days: days,
          kind: TrendKind.stacked,
          values: zone(3),
          values2: zone(4),
          colorOf: (_) => C.yellow,
          color2: C.orange,
          format: hmOfMin,
          legend: const [('Zone 4', C.yellow), ('Zone 5', C.orange)],
        ),
        const SizedBox(height: S.x3),
      ],
      ...weeklyTrendCards(c, d.trends, const ['steps', 'calories']),
      if (strengthWeek.any((v) => v != null)) ...[
        WeekTrendCard(
          title: 'Strength activity time',
          days: days,
          values: strengthWeek,
          format: hmOfMin,
          colorOf: (_) => blue,
        ),
        const SizedBox(height: S.x3),
      ],
    ];
    if (!d.trends.values.any((s) => s.isNotEmpty) && d.zoneHistory.isEmpty) {
      return const [];
    }
    return [
      Padding(
        padding: const EdgeInsets.only(top: S.x6, bottom: S.x3),
        child: Text(isToday ? 'Weekly Trends' : 'Recent weekly trends',
            style: F.t2.copyWith(color: p.ink)),
      ),
      ...cards,
    ];
  }

  Widget _missingScore(AppLocalizations? l, DayStrainData d) {
    final why = whyFromNote(d.note, unit: 'days');
    final saw = (d.wornMin ?? 0) > 0 || (d.coveragePct ?? 0) > 0;
    return StatusCard(
      'Strain unavailable',
      why ?? (l?.dayStrainNoReasonBody ??
          'Nothing recorded says why this day produced no strain.'),
      fix: saw ? '' : (l?.dayStrainWearBandFix ?? 'Wear the band through the day'),
      icon: LucideIcons.trendingUp,
    );
  }

  // ── effort trace ────────────────────────────────────────────────────────────
  List<Widget> _trace(P p, AppLocalizations? l, DayStrainData d) {
    if (!d.hasCurve) {
      final s = d.strain;
      if (s == null) return const [];
      return [
        StatusCard(
          l?.dayStrainNoMinuteTraceTitle ?? 'No minute-by-minute trace for this day',
          l?.dayStrainScoredNoTraceBody(s.toStringAsFixed(1)) ??
              'The stored score is ${s.toStringAsFixed(1)}. The minute-level trace is unavailable.',
          icon: LucideIcons.trendingUp,
        ),
      ];
    }
    final axis = AxisSpec.of(d.curve.whereType<double>(), floor: 0)!;
    final drawn = d.curve.where((v) => v != null).length;
    return [
      Surface(
        child: Column(children: [
          ChartFrame(
            title: l?.dayStrainChartTitle ?? 'STRAIN THROUGH THE DAY',
            unit: '0–21',
            height: 170,
            yAxis: axis,
            xLabels: const ['00:00', '12:00', '24:00'],
            series: d.curve,
            footnote: l?.dayStrainChartFootnote(drawn) ??
                'Based on $drawn recorded waking minutes. '
                    'Gaps mark minutes with no strain reading.',
            child: CustomPaint(
              size: Size.infinite,
              painter: LineChart(d.curve, p.on(C.strain),
                  axis: axis, t: animate(context, 1)),
            ),
          ),
          if (d.peakHr != null || d.wornMin != null) ...[
            const SizedBox(height: S.x4),
            InlineMetrics([
              if (d.peakHr != null)
                (l?.dayStrainPeakHr ?? 'Peak HR', '${d.peakHr} bpm', C.red),
              if (d.wornMin != null)
                (l?.dayStrainWorn ?? 'Worn', '${d.wornMin} min', C.teal),
            ]),
          ],
        ]),
      ),
    ];
  }

  // ── where the effort sat ───────────────────────────────────────────────────
  List<Widget> _zones(P p, AppLocalizations? l, DayStrainData d) {
    final z = d.zoneMin;
    if (z == null) return const [];
    final total = z.fold<int>(0, (a, b) => a + b);
    if (total <= 0) return const [];
    return [
      Section(
        l?.dayStrainTimeInZonesSection ?? 'Time in zones',
        Surface(
          child: ChartFrame(
            title: l?.dayStrainZonesChartTitle ?? 'TIME IN ZONES',
            unit: 'minutes',
            height: 10,
            legend: [
              for (var i = 0; i < 5; i++)
                ('Z${i + 1} · ${z[i]}m', ZoneBar.cols(p)[i]),
            ],
            // TS-03/TS-04 — the edges, and where THIS day's came from. Stated
            // per day, not as a standing hedge: the same screen tomorrow can be
            // banded on a measured ceiling, and a footnote that still said
            // "estimated from your age" would then be false. The 28-day
            // distribution is NOT here — it lives one tap away and is gated on
            // the same anchors (TS-05).
            footnote: zonesWhy(d.zoneSource, d.zoneMaxHr, l),
            child: CustomPaint(
              size: Size.infinite,
              painter: ZoneBar([for (final v in z) v / total], p),
            ),
          ),
        ),
        // Progressive disclosure: this day screen gains a LINK, not a row. The
        // ceiling, the edges in bpm and the 28-day distribution are all one tap
        // behind it.
        action: l?.dayStrainHowSet ?? 'How these are set',
        onAction: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ZonesDetail())),
      ),
    ];
  }

  // ── the inputs, named ──────────────────────────────────────────────────────
  Widget _inputs(P p, AppLocalizations? l, DayStrainData d) {
    final max = d.maxHrUsed;
    return Surface(
      elevation: 0,
      color: p.card2,
      child: Text(
        [
          l?.dayStrainInputsBase ??
              "Minutes in WHOOP's heart-rate zones (40–90 % of your heart-rate reserve) plus the time the band was worn, on WHOOP's 0–21 scale, fitted to your WHOOP export.",
          if (max != null)
            l?.dayStrainInputsMaxHr(max.round()) ??
                'It was integrated against an assumed maximum of '
                    '${max.round()} bpm — estimated from your age and your strap, '
                    'not measured.',
          // Said out loud because the zone bar above can now be banded on a
          // MEASURED ceiling while this number is still the age estimate, and
          // two different ceilings on one screen with nothing saying so is
          // exactly the defect TS-03a removed.
          if (max != null && d.zoneSource != null && d.zoneSource != 'tanaka')
            l?.dayStrainInputsMeasuredCeilingNote ??
                'The zone bar above uses the measured ceiling instead; strain has '
                    'not been moved onto it, because that would rewrite every '
                    'strain score you have ever seen.',
          l?.dayStrainInputsRhrAnchor ??
              'The other anchors are your resting heart rate from the night '
                  'before (or your most recent measured night, up to 7 days '
                  'back) and your usual awake heart rate, so ordinary living '
                  'does not count as strain.',
        ].join(' '),
        style: F.cap.copyWith(color: p.ink3, height: 1.5),
      ),
    );
  }
}
