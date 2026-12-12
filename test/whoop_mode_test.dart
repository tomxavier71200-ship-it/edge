// Profile → Settings → App style → WHOOP mode: WHOOP's three-tab bar with the
// coach disc and its spaced-capital titles. Off is Koop's own bar, untouched.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/app_shell.dart';
import 'package:openstrap_edge/ui2/charts.dart';
import 'package:openstrap_edge/ui2/grammar.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:openstrap_edge/ui2/week_trend.dart';

Widget _shell({VoidCallback? coach}) => MaterialApp(
      home: AppShell(
        builder: (c, d) => Text('body ${d.name}'),
        onAction: (c, select) {},
        onCoach: coach == null ? null : (c) => coach(),
      ),
    );

void main() {
  late Skin originalSkin;
  late bool? originalLayout;
  late int originalRevision;
  setUp(() {
    originalSkin = P.skin;
    originalLayout = Look.whoopLayout;
    originalRevision = Look.rev;
  });
  tearDown(() {
    P.skin = originalSkin;
    Look.whoopLayout = originalLayout;
    Look.rev = originalRevision;
  });

  testWidgets('Koop mode keeps its own bar and the + button', (t) async {
    P.skin = Skin.carbon;
    Look.whoopLayout = false;
    await t.pumpWidget(_shell(coach: () {}));
    expect(find.text('Workout'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.byType(CoachDisc), findsNothing);
  });

  testWidgets('WHOOP mode: Home, Health, More and the coach disc', (t) async {
    P.skin = Skin.whoop;
    Look.whoopLayout = true;
    var opened = 0;
    await t.pumpWidget(_shell(coach: () => opened++));
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Health'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Workout'), findsNothing);
    expect(find.text('You'), findsNothing);
    await t.tap(find.byType(CoachDisc));
    expect(opened, 1);
  });

  testWidgets('WHOOP mode titles are spaced capitals', (t) async {
    P.skin = Skin.whoop;
    Look.whoopLayout = true;
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: Column(children: [
      NavBar('Health monitor'),
      ScreenTitle('Health'),
    ]))));
    expect(find.text('HEALTH MONITOR'), findsOneWidget);
    expect(find.text('HEALTH'), findsOneWidget);
  });

  testWidgets('WHOOP navigation title stays geometrically centered', (t) async {
    P.skin = Skin.whoop;
    Look.whoopLayout = true;
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: NavBar(
          'Today',
          trailing: Icon(Icons.info_outline),
        ),
      ),
    ));
    final screenCenter = t.getSize(find.byType(Scaffold)).width / 2;
    expect(t.getCenter(find.text('TODAY')).dx, closeTo(screenCenter, .1));
  });

  testWidgets('WHOOP navigation and the open tab persist across palettes at 320pt', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 844);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    Look.whoopLayout = true;
    final shell = AppShell(
      builder: (_, domain) => Surface(child: Text('body ${domain.name}')),
      onCoach: (_) {},
    );

    Future<void> pumpSkin(Skin skin, Brightness brightness) async {
      P.skin = skin;
      Look.rev++;
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(brightness).copyWith(platform: TargetPlatform.iOS),
        home: shell,
      ));
      await t.pumpAndSettle();
    }

    await pumpSkin(Skin.whoop, Brightness.dark);
    await t.tap(find.text('Health'));
    await t.pumpAndSettle();

    for (final brightness in Brightness.values) {
      for (final skin in Skin.values) {
        await pumpSkin(skin, brightness);
        final body = find.text('body health');
        expect(body, findsOneWidget);
        expect(find.text('More'), findsOneWidget);
        expect(find.byType(CoachDisc), findsOneWidget);
        expect(find.text('Workout'), findsNothing);
        final card = t.widget<Container>(find.ancestor(
          of: body,
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.decoration is BoxDecoration,
          ),
        ).first);
        final palette = P(brightness == Brightness.dark);
        final decoration = card.decoration! as BoxDecoration;
        expect(decoration.color, palette.card);
        expect(
          decoration.gradient,
          brightness == Brightness.dark && skin == Skin.whoop
              ? kWhoopCardGlow
              : null,
        );
        expect(t.takeException(), isNull);
      }
    }
  });

  test('Optimal markers use the palette while the WHOOP layout is on', () {
    Look.whoopLayout = true;
    const light = P(false);
    expect(P.contrast(band3Color(light, Band3.optimal), light.card2),
        greaterThanOrEqualTo(4.5));
    const dark = P(true);
    P.skin = Skin.slate;
    expect(band3Color(dark, Band3.optimal), dark.on(C.green));
    P.skin = Skin.whoop;
    expect(band3Color(dark, Band3.optimal), kWhoopOptimal);
  });

  test('sleep and strain charts repaint for a palette change', () {
    Look.whoopLayout = true;
    P.skin = Skin.whoop;
    const palette = P(true);
    const stages = [SleepStage.awake, SleepStage.light];
    const zones = [.4, .2, .2, .1, .1];
    final oldNight = Hypnogram(stages, palette);
    final oldZones = ZoneBar(zones, palette);

    expect(Hypnogram(stages, palette).shouldRepaint(oldNight), isFalse);
    expect(ZoneBar(zones, palette).shouldRepaint(oldZones), isFalse);

    P.skin = Skin.ocean;
    expect(Hypnogram(stages, palette).shouldRepaint(oldNight), isTrue);
    expect(ZoneBar(zones, palette).shouldRepaint(oldZones), isTrue);
  });
}
