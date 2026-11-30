import 'package:flutter/material.dart';

import 'grammar.dart' show NavBar, pageBackButton;
import 'koop_mark.dart';
import 'theme.dart';

/// A scrolling page title that stays at the same leading edge as its content.
class KoopPageHeading extends StatelessWidget {
  final String title;
  final String subtitle;

  const KoopPageHeading(this.title, {super.key, this.subtitle = ''});

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: S.x2, bottom: S.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: F.pageTitle.copyWith(color: p.ink)),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: S.x2),
            Text(subtitle, style: F.body.copyWith(color: p.ink2)),
          ],
        ],
      ),
    );
  }
}

/// Shared frame for Koop drill-downs. On iPhone the date control gets its own
/// full-width row and the title scrolls with the content at large text sizes.
class KoopPageBody extends StatelessWidget {
  final String title, subtitle;
  final Widget? center, trailing;
  final EdgeInsets padding;
  final List<Widget> children;

  const KoopPageBody({
    super.key,
    required this.title,
    this.subtitle = '',
    this.center,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
    required this.children,
  });

  static bool usesLargeTitle(BuildContext context) =>
      Theme.of(context).platform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final largeTitle = usesLargeTitle(context);
    final p = P.of(context);
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: largeTitle ? 680 : double.infinity,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  left: padding.left,
                  right: padding.right,
                ),
                child: largeTitle
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Row(
                          children: [
                            pageBackButton(context),
                            const SizedBox(width: S.x3),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child:
                                    trailing ??
                                    SizedBox(
                                      width: 52,
                                      height: 44,
                                      child: CustomPaint(
                                        painter: KoopMarkPainter(
                                          mono: p.accent,
                                        ),
                                      ),
                                    ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : NavBar(
                        title,
                        sub: subtitle,
                        center: center,
                        trailing: trailing,
                      ),
              ),
              Expanded(
                child: ListView(
                  padding: padding,
                  keyboardDismissBehavior: largeTitle
                      ? ScrollViewKeyboardDismissBehavior.onDrag
                      : ScrollViewKeyboardDismissBehavior.manual,
                  children: [
                    if (largeTitle && title.isNotEmpty)
                      KoopPageHeading(title, subtitle: subtitle),
                    if (largeTitle && center != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: S.x3),
                        child: center!,
                      ),
                    ...children,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
