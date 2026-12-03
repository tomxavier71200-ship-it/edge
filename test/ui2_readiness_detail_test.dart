import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/readiness_detail.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> _day(int? score) => {
  'daily': {
    'readiness': {
      'value': score,
      if (score == null) 'note': 'why:waiting for overnight data',
    },
  },
};

class _Repository extends LocalRepository {
  Future<Map<String, dynamic>> current = Future.value(_day(null));
  int recoveryReads = 0;

  @override
  Future<Map<String, dynamic>> getToday() => current;

  @override
  Future<Map<String, dynamic>> getInsights() async => const {};

  @override
  Future<Map<String, dynamic>> getChart(
    String metric, {
    int? from,
    int? to,
    Set<String> signals = const {},
  }) async {
    if (metric != 'recovery') return const {};
    recoveryReads++;
    return {
      'points': [
        {'t': DateTime.now().millisecondsSinceEpoch ~/ 1000, 'v': 70 + recoveryReads},
      ],
    };
  }
}

void main() {
  test('Recovery uses one chart read for the history and its contributor row', () async {
    final repo = _Repository();
    final data = await ReadinessData.load(repo);
    expect(repo.recoveryReads, 1);
    expect(data.series.last, 71);
    expect(data.trends['readiness']!.single.v, 71);
  });

  testWidgets('open Recovery updates and discards an older in-flight read', (
    tester,
  ) async {
    final repo = _Repository();
    final app = AppState.forTesting()..repo = repo;
    addTearDown(app.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: const ReadinessDetail(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Recovery is not scored'), findsOneWidget);

    final oldRead = Completer<Map<String, dynamic>>();
    repo.current = oldRead.future;
    app.bumpInsights();
    repo.current = Future.value(_day(74));
    app.bumpInsights();
    await tester.pumpAndSettle();
    expect(find.text('74%'), findsOneWidget);
    expect(find.text('Recovery is not scored'), findsNothing);

    oldRead.complete(_day(52));
    await tester.pumpAndSettle();
    expect(find.text('74%'), findsOneWidget);
    expect(find.text('52%'), findsNothing);
  });
}
