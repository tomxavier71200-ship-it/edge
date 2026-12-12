// The WHOOP layout preference and appearance choices persist independently.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final oldSkin = P.skin;
    final oldAccent = P.accentColor;
    final oldRing = Look.ring;
    final oldRounded = Look.rounded;
    final oldCompact = Look.compact;
    final oldScale = Look.textScale;
    final oldLayout = Look.whoopLayout;
    final oldRev = Look.rev;
    addTearDown(() {
      P.skin = oldSkin;
      P.accentColor = oldAccent;
      Look.ring = oldRing;
      Look.rounded = oldRounded;
      Look.compact = oldCompact;
      Look.textScale = oldScale;
      Look.whoopLayout = oldLayout;
      Look.rev = oldRev;
    });
    SharedPreferences.setMockInitialValues({});
  });

  test('WHOOP layout works with every palette and repaints without restyling',
      () async {
    final theme = await ThemeController.bootstrap();
    addTearDown(theme.dispose);
    await theme.setAccent(kAccents[2].$2);
    await theme.setLook(
      ring: RingStyle.glow,
      rounded: true,
      compact: true,
      textScale: 1.2,
    );

    for (final skin in Skin.values) {
      await theme.setSkin(skin);
      expect(theme.whoopLook, isFalse, reason: skin.label);
      final p = P(true);
      final before = buildTheme(Brightness.dark);
      final fill = p.card;
      final scoreInk = p.on(C.green);
      final fade = pageFade(p).colors;

      await theme.setWhoopLook(true);
      expect(Look.whoop, isTrue, reason: skin.label);
      final after = buildTheme(Brightness.dark);
      expect(after.extension<LookStamp>(), isNot(before.extension<LookStamp>()));
      expect(p.card, fill);
      expect(p.on(C.green), scoreInk);
      expect(pageFade(p).colors, fade);
      expect(P.skin, skin);
      expect(P.accentColor, kAccents[2].$2);
      expect(Look.ring, RingStyle.glow);
      expect(Look.rounded, isTrue);
      expect(Look.compact, isTrue);
      expect(Look.textScale, 1.2);

      await theme.setWhoopLook(false);
      expect(Look.whoop, isFalse, reason: skin.label);
      expect(P.skin, skin);
    }
  });

  test('a palette change in WHOOP layout survives restart and switching off',
      () async {
    final theme = await ThemeController.bootstrap();
    addTearDown(theme.dispose);
    await theme.setWhoopLook(true);
    await theme.setSkin(Skin.ocean);
    await theme.setAccent(kAccents[1].$2);
    expect(theme.whoopLook, isTrue);

    final reloaded = await ThemeController.bootstrap();
    addTearDown(reloaded.dispose);
    expect(reloaded.whoopLook, isTrue);
    expect(reloaded.skin, Skin.ocean);
    expect(reloaded.accent, kAccents[1].$2);
    await reloaded.setWhoopLook(false);
    expect(reloaded.skin, Skin.ocean);
    expect(reloaded.accent, kAccents[1].$2);

    await reloaded.setSkin(Skin.whoop);
    final whoopPalette = await ThemeController.bootstrap();
    addTearDown(whoopPalette.dispose);
    expect(whoopPalette.whoopLook, isFalse);
    expect(whoopPalette.skin, Skin.whoop);
  });

  test('legacy WHOOP settings migrate without changing the saved appearance',
      () async {
    const snapshot = '{"skin":"midnight"}';
    SharedPreferences.setMockInitialValues({
      'ui.skin': 'whoop',
      'ui.accent': kAccents[3].$2.toARGB32(),
      'ui.ring_style': 'classic',
      'ui.numbers_rounded': true,
      'ui.compact': true,
      'ui.text_scale': 1.15,
      'ui.before_whoop': snapshot,
    });
    final theme = await ThemeController.bootstrap();
    addTearDown(theme.dispose);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ui.whoop_layout'), isTrue);
    expect(prefs.getString('ui.before_whoop'), snapshot);
    expect(theme.whoopLook, isTrue);
    expect(theme.skin, Skin.whoop);
    expect(theme.accent, kAccents[3].$2);
    expect(Look.ring, RingStyle.classic);
    expect(Look.rounded, isTrue);
    expect(Look.compact, isTrue);
    expect(Look.textScale, 1.15);

    await theme.resetLook();
    expect(theme.whoopLook, isTrue);
    expect(theme.skin, Skin.carbon);
    expect(prefs.containsKey('ui.before_whoop'), isFalse);
    expect(prefs.getBool('ui.whoop_layout'), isTrue);
  });

  test('standalone previews can still opt into the matching layout and skin',
      () {
    Look.whoopLayout = null;
    P.skin = Skin.whoop;
    expect(Look.whoop, isTrue);
    expect(const P(true).usesWhoopPalette, isTrue);
    expect(const P(false).usesWhoopPalette, isFalse);
    expect(const P(true).on(C.green), kWhoopInk[C.green]);
    expect(pageFade(const P(true)).colors.length, 3);

    P.skin = Skin.carbon;
    expect(Look.whoop, isFalse);
    expect(const P(true).usesWhoopPalette, isFalse);
    expect(pageFade(const P(true)).colors.length, 2);
  });

  test('the WHOOP surfaces are the ones sampled from its screens', () {
    expect(Skin.whoop.top, const Color(0xFF242F34));
    expect(Skin.whoop.bottom, const Color(0xFF0E1313));
  });
}
