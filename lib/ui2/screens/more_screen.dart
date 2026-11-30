// More — the shell's fifth slot, and the "+" action sheet.
//
// More is where the domains that lost their bar slot live (Nutrition,
// Wellness), plus the coach, the alarm and profile. It is a list of doors: it
// shows no numbers of its own.
//
// The action sheet is what the centre "+" opens: the things you DO, one tap
// from any tab. Starting a workout switches to the Workout tab rather than
// duplicating its activity picker here.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../app_shell.dart';
import '../koop_page.dart';
import '../profile/devices.dart';
import '../profile/settings.dart';
import '../../l10n/app_localizations.dart';
import '../grammar.dart';
import '../profile/alarm.dart';
import '../profile/customize.dart';
import '../profile/data.dart' show DataScreen;
import '../../cloud/cloud_sync.dart';
import '../profile/profile.dart';
import '../theme.dart';
import 'calm_breathing.dart';
import 'coach.dart';
import 'home_screen.dart' show go, pad;
import 'journal_compose.dart';
import 'records_screen.dart' show RecordsScreen;
import 'log_food.dart';
import 'healthspan_screen.dart';
import 'monthly_report.dart';
import 'strength_screen.dart';
import 'vo2max_screen.dart';
import 'blood_pressure_screen.dart' show BloodPressureScreen;
import 'wellness_screen.dart' show JournalFindings;

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    void open(ShellDomain d) => ShellScope.maybeOf(c)?.select(d);

    return ListView(padding: pad, children: [
      KoopPageHeading(Look.whoop ? 'More' : 'You'),
      settingsGroup(c, 'Your Koop', [
        SetRow(LucideIcons.user, C.blue, l?.profileTitle ?? 'Profile',
            sub: l?.profileEditProfileSub ?? 'Sex, age, height, weight',
            onTap: () => go(c, const ProfileHome())),
        SetRow(LucideIcons.watch, C.blue, l?.profileMyDevices ?? 'My devices',
            sub: 'Band connection and sensors',
            onTap: () => go(c, const MyDevices())),
        SetRow(LucideIcons.settings, C.purple,
            l?.settingsNavTitle ?? 'Settings',
            onTap: () => go(c, const MoreSettings())),
        SetRow(LucideIcons.trophy, C.yellow, 'Personal records',
            onTap: () => go(c, const RecordsScreen())),
        SetRow(LucideIcons.slidersHorizontal, C.purple, 'Customize',
            sub: 'Home layout, dashboard and appearance',
            onTap: () => go(c, const CustomizeScreen())),
        ListenableBuilder(
          listenable: CloudSync.instance,
          builder: (c, _) {
            final cloud = CloudSync.instance;
            return SetRow(
              LucideIcons.cloud, C.teal, 'Koop Cloud',
              sub: !cloud.on
                  ? 'Backups and dashboard sync'
                  : cloud.busy
                      ? 'Syncing…'
                      : cloud.lastError ??
                          cloudAgo(cloud.role == CloudRole.send
                              ? cloud.lastUp : cloud.remoteSeen),
              onTap: () => go(c, const DataScreen()),
            );
          },
        ),
      ]),
      settingsGroup(c, 'Track', [
        if (Look.whoop)
          SetRow(LucideIcons.dumbbell, C.domMove, 'Workout',
              onTap: () => open(ShellDomain.workout)),
        SetRow(LucideIcons.utensils, C.domFood, 'Nutrition',
            onTap: () => open(ShellDomain.nutrition)),
        SetRow(LucideIcons.leaf, C.domMind, 'Wellness',
            onTap: () => open(ShellDomain.wellness)),
        SetRow(LucideIcons.alarmClock, C.yellow, 'Smart alarm',
            onTap: () => go(c, const AlarmScreen())),
      ]),
      settingsGroup(c, 'Insights', [
        SetRow(LucideIcons.sparkles, kCoachAccent, 'Coach',
            onTap: () => go(c, const CoachScreen())),
        SetRow(LucideIcons.heartHandshake, C.green, 'Healthspan',
            onTap: () => go(c, const HealthspanScreen())),
        SetRow(LucideIcons.gauge, C.green, 'VO2 max',
            onTap: () => go(c, const Vo2maxScreen())),
        SetRow(LucideIcons.heartPulse, C.red, 'Blood pressure',
            onTap: () => go(c, const BloodPressureScreen())),
        SetRow(LucideIcons.dumbbell, C.strain, 'Strength',
            onTap: () => go(c, const StrengthScreen())),
        SetRow(LucideIcons.scatterChart, C.domMind, 'Journal insights',
            onTap: () => go(c, const JournalFindings())),
        SetRow(LucideIcons.calendarDays, C.blue, 'Weekly report',
            onTap: () => go(c, const PeriodReport(ReportPeriod.week))),
        SetRow(LucideIcons.calendarRange, C.blue, 'Monthly report',
            onTap: () => go(c, const PeriodReport(ReportPeriod.month))),
      ]),
      const SizedBox(height: S.x8),
    ]);
  }
}

/// A consistently aligned More door: icon, copy and one trailing affordance.
class DoorTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, sub;
  final VoidCallback? onTap;
  const DoorTile(this.icon, this.color, this.title, this.sub,
      {super.key, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      onTap: onTap,
      semanticLabel: '$title. $sub',
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: R.rMd,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [p.wash(color), p.card2],
            ),
          ),
          child: Icon(icon, size: 22, color: p.on(color)),
        ),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: F.body.copyWith(
                      color: p.ink, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(sub, style: F.cap.copyWith(color: p.ink3)),
            ],
          ),
        ),
        const SizedBox(width: S.x2),
        Icon(LucideIcons.chevronRight, size: 17, color: p.ink3),
      ]),
    );
  }
}

/// A wide door: icon, title and line, chevron.
class DoorRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, sub;
  final VoidCallback? onTap;
  const DoorRow(this.icon, this.color, this.title, this.sub,
      {super.key, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      onTap: onTap,
      semanticLabel: '$title. $sub',
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration:
              BoxDecoration(color: p.wash(color), shape: BoxShape.circle),
          child: Icon(icon, size: 22, color: p.on(color)),
        ),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: F.head.copyWith(color: p.ink)),
            Text(sub, style: F.cap.copyWith(color: p.ink3)),
          ]),
        ),
        Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
      ]),
    );
  }
}

/// A featured door: a soft gradient of its colour, a line about it and a
/// call to action.
class FeatureCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, sub, cta;
  final VoidCallback? onTap;
  const FeatureCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.sub,
    required this.cta,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$title. $sub',
      child: Container(
        padding: const EdgeInsets.all(S.x5),
        decoration: BoxDecoration(
          borderRadius: R.rLg,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [p.wash(color), p.card],
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: p.on(color)),
            const SizedBox(width: S.x2),
            Flexible(
              child: Text(title.toUpperCase(),
                  style: F.over.copyWith(
                      color: p.on(color),
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: S.x2),
          Text(sub, style: F.head.copyWith(color: p.ink)),
          const SizedBox(height: S.x3),
          Text('$cta  →',
              style:
                  F.cap.copyWith(color: p.on(color), fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

/// The centre "+". [select] is the shell's own tab switch — the sheet lives
/// above the shell on the navigator, so it cannot look the shell up itself.
Future<void> showActionSheet(
    BuildContext c, ValueChanged<ShellDomain> select) {
  final p = P.of(c);
  return showModalBottomSheet<void>(
    context: c,
    sheetAnimationStyle: sheetMotion(c),
    backgroundColor: p.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl)),
    ),
    builder: (sheet) {
      // Close the sheet, THEN act — a route pushed from under an open sheet
      // would slide in behind it.
      void then(VoidCallback act) {
        Navigator.of(sheet).pop();
        act();
      }

      Widget tile(IconData icon, Color color, String title, String sub,
              VoidCallback act) =>
          DoorTile(icon, color, title, sub, onTap: () => then(act));
      Widget pair(Widget a, Widget b) => IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: a),
              const SizedBox(width: S.x3),
              Expanded(child: b),
            ]),
          );
      // Scrolls rather than clips: at a large text size four rows outgrow
      // the sheet's default height and the last one was cut off.
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: S.x10,
              height: S.x1,
              decoration: BoxDecoration(color: p.line, borderRadius: R.rPill),
            ),
            const SizedBox(height: S.x4),
            pair(
              tile(LucideIcons.play, C.blue, 'Start workout',
                  'Track an activity live', () => select(ShellDomain.workout)),
              tile(LucideIcons.notebookPen, C.purple, 'Log journal',
                  'How today went', () => go(c, const JournalCompose())),
            ),
            const SizedBox(height: S.x3),
            pair(
              tile(LucideIcons.wind, C.teal, 'Breathe',
                  'A few calm minutes', () => go(c, const CalmBreathing())),
              tile(LucideIcons.utensils, C.domFood, 'Log food',
                  'A meal or snack', () => LogFoodSheet.show(c)),
            ),
            const SizedBox(height: S.x2),
          ]),
        ),
      );
    },
  );
}
