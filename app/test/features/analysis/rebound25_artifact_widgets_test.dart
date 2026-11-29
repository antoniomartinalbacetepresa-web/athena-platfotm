import 'dart:async';
import 'dart:convert';

import 'package:app/features/analysis/presentation/widgets/rebound25_artifact_history_panel.dart';
import 'package:app/features/analysis/presentation/widgets/rebound25_research_panel.dart';
import 'package:app/features/analysis/services/rebound25_artifact_service.dart';
import 'package:app/features/analysis/services/rebound25_research_service.dart';
import 'package:app/features/auth/models/auth_account.dart';
import 'package:app/features/auth/services/auth_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fixtures/rebound25_artifact_fixture.dart';

Rebound25Artifact _artifact() {
  final data =
      (jsonDecode(rebound25ArtifactFixture) as Map<String, dynamic>)['data']
          as Map<String, dynamic>;
  return Rebound25Artifact(
    artifactHash: data['artifactHash'] as String,
    createdAt: DateTime.parse(data['createdAt'] as String),
    seriesAsOf: DateTime.parse((data['result'] as Map)['asOf'] as String),
    parameters: Map<String, dynamic>.unmodifiable(
      (data['result'] as Map)['parameters'] as Map<String, dynamic>,
    ),
    result: Rebound25ResearchResult.fromJson(
      data['result'] as Map<String, dynamic>,
      request: data['request'] as Map<String, dynamic>,
    ),
  );
}

Rebound25Artifact _otherArtifact() {
  final original = _artifact();
  return Rebound25Artifact(
    artifactHash: 'f' * 64,
    createdAt: original.createdAt,
    result: original.result,
    parameters: original.parameters,
  );
}

Rebound25CostSensitivity _costReport() => Rebound25CostSensitivity(
  scenarios: [
    Rebound25CostScenario(
      multiplier: 1,
      calculated: true,
      closedTradeCount: 1,
      totalNetPnl: -1,
      maxClosedTradeDrawdown: 1,
      deltaNetPnlFromBaseline: 0,
    ),
    Rebound25CostScenario(
      multiplier: 2,
      calculated: true,
      closedTradeCount: 1,
      totalNetPnl: -2,
      maxClosedTradeDrawdown: 2,
      deltaNetPnlFromBaseline: -1,
    ),
    Rebound25CostScenario(multiplier: 4, calculated: false),
  ],
  availableAt: _artifact().createdAt,
  seriesAsOf: DateTime.utc(2026, 2, 9, 18),
  reportGeneratedAt: DateTime.now().toUtc(),
  currency: 'USD',
);

class _Artifacts extends Rebound25ArtifactService {
  int lists = 0, gets = 0, saves = 0;
  int costCalls = 0;
  bool failCosts = false;
  Future<Rebound25CostSensitivity>? pendingCosts;
  @override
  Future<Rebound25CostSensitivity> loadCostSensitivity(
    Rebound25Artifact artifact,
  ) async {
    costCalls++;
    if (failCosts) {
      failCosts = false;
      throw StateError('Synthetic interruption');
    }
    return pendingCosts ?? _costReport();
  }

  bool includeComparison = false, failCompare = false;
  int compareCalls = 0;
  Future<Rebound25ClosedTradeComparison>? pendingComparison;
  @override
  Future<Rebound25ClosedTradeComparison> compareClosedTradeRisk(
    Rebound25Artifact left,
    Rebound25Artifact right,
  ) async {
    compareCalls++;
    expect(left.artifactHash, _artifact().artifactHash);
    expect(right.artifactHash, _otherArtifact().artifactHash);
    if (failCompare) {
      failCompare = false;
      throw StateError('Synthetic interruption');
    }
    if (pendingComparison != null) {
      return pendingComparison!;
    }
    final risk = await _Artifacts().loadClosedTradeRisk(left);
    return Rebound25ClosedTradeComparison(
      left: risk,
      right: risk,
      deltaNetPnl: 0,
      deltaMaxClosedTradeDrawdown: 0,
      changedParameters: ['commission_bps', 'order_units'],
      leftParameters: left.parameters,
      rightParameters: {
        ...right.parameters,
        'commission_bps': 2,
        'order_units': 2,
      },
      sameCostAssumptions: false,
      samePositionUnits: false,
      reportGeneratedAt: DateTime.now().toUtc(),
    );
  }

  bool failList = false;
  Future<Rebound25Artifact>? pendingGet;
  Future<Rebound25Artifact>? pendingSave;
  bool paginated = false;
  bool failMore = false;
  Future<Rebound25ArtifactPage>? pendingMore;
  final cursors = <String?>[];
  int riskCalls = 0;
  bool failRisk = false;
  Future<Rebound25ClosedTradeRisk>? pendingRisk;
  @override
  Future<Rebound25ClosedTradeRisk> loadClosedTradeRisk(
    Rebound25Artifact artifact,
  ) async {
    riskCalls++;
    if (failRisk) {
      failRisk = false;
      throw StateError('Synthetic interruption');
    }
    return pendingRisk ??
        Rebound25ClosedTradeRisk(
          closedTradeCount: 1,
          winCount: 0,
          lossCount: 1,
          flatCount: 0,
          grossProfit: 0,
          grossLoss: -artifact.result.totalNetPnl,
          totalNetPnl: artifact.result.totalNetPnl,
          maxClosedTradeDrawdown: -artifact.result.totalNetPnl,
          profitFactor: 0,
          winRate: 0,
          availableAt: artifact.createdAt,
          seriesAsOf: DateTime.utc(2026, 2, 9, 18),
          reportGeneratedAt: DateTime.now().toUtc(),
          currency: 'USD',
        );
  }

  @override
  Future<Rebound25ArtifactPage> listPage({String? before}) async {
    cursors.add(before);
    if (before != null) {
      if (failMore) {
        failMore = false;
        throw StateError('Synthetic interruption');
      }
      return pendingMore ??
          Rebound25ArtifactPage(
            items: [
              Rebound25ArtifactEntry(
                artifactHash: 'f' * 64,
                createdAt: _artifact().createdAt.subtract(
                  const Duration(days: 1),
                ),
              ),
            ],
          );
    }
    return Rebound25ArtifactPage(
      items: await list(),
      nextCursor: paginated ? _artifact().artifactHash : null,
    );
  }

  @override
  Future<List<Rebound25ArtifactEntry>> list() async {
    lists++;
    if (failList) {
      failList = false;
      throw StateError('Synthetic interruption');
    }
    return [_artifact(), if (includeComparison) _otherArtifact()];
  }

  @override
  Future<Rebound25Artifact> get(String hash) {
    gets++;
    if (includeComparison && hash == _otherArtifact().artifactHash) {
      return Future.value(_otherArtifact());
    }
    expect(hash, _artifact().artifactHash);
    return pendingGet ?? Future.value(_artifact());
  }

  @override
  Future<Rebound25Artifact> save(
    Map<String, dynamic> request, {
    required String expectedResultFingerprint,
  }) {
    saves++;
    expect(expectedResultFingerprint, _artifact().result.resultFingerprint);
    return pendingSave ?? Future.value(_artifact());
  }
}

class _Research extends Rebound25ResearchService {
  @override
  Future<Rebound25ResearchResult> run(Map<String, dynamic> request) async =>
      _artifact().result;
}

void _owner(int id) {
  final now = DateTime.now().toUtc();
  AuthSession.instance.establish(
    accessToken: 'synthetic-$id',
    account: AuthAccount(
      id: id,
      email: '$id@example.invalid',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
}

Widget _surface(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);
Future<void> _tap(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  testWidgets(
    'cost scenarios load only explicitly and retry without modifying the saved simulation',
    (tester) async {
      _owner(1);
      final service = _Artifacts()..failCosts = true;
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      await _tap(
        tester,
        ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
      );
      await tester.pumpAndSettle();
      expect(service.costCalls, 0);
      await _tap(tester, const Key('rebound25-artifact-cost-load'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('rebound25-artifact-cost-error')),
        findsOneWidget,
      );
      await _tap(tester, const Key('rebound25-artifact-cost-load'));
      await tester.pumpAndSettle();
      expect(service.costCalls, 2);
      expect(service.saves, 0);
      expect(
        find.byKey(const Key('rebound25-artifact-cost-result')),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'los costes hipotéticos pueden cambiar las salidas',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Costes ×4: no calculable'), findsOneWidget);
    },
  );
  for (final ownerChange in [true, false]) {
    testWidgets(
      'late cost report ignored after ${ownerChange ? 'owner change' : 'same-artifact reload'}',
      (tester) async {
        _owner(1);
        final pending = Completer<Rebound25CostSensitivity>();
        final service = _Artifacts()..pendingCosts = pending.future;
        await tester.pumpWidget(
          _surface(Rebound25ArtifactHistoryPanel(service: service)),
        );
        await _tap(tester, const Key('rebound25-artifact-history-load'));
        await tester.pumpAndSettle();
        final open = ValueKey(
          'rebound25-artifact-open-${_artifact().artifactHash}',
        );
        await _tap(tester, open);
        await tester.pumpAndSettle();
        await _tap(tester, const Key('rebound25-artifact-cost-load'));
        if (ownerChange) {
          _owner(2);
          await tester.pump();
        } else {
          tester.widget<TextButton>(find.byKey(open)).onPressed!();
          await tester.idle();
          await tester.pump();
        }
        pending.complete(_costReport());
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('rebound25-artifact-cost-result')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('rebound25-artifact-cost-loading')),
          findsNothing,
        );
      },
    );
  }
  testWidgets('previous cost results clear on immediate same-artifact reload', (
    tester,
  ) async {
    _owner(1);
    final service = _Artifacts();
    await tester.pumpWidget(
      _surface(Rebound25ArtifactHistoryPanel(service: service)),
    );
    await _tap(tester, const Key('rebound25-artifact-history-load'));
    await tester.pumpAndSettle();
    final open = ValueKey(
      'rebound25-artifact-open-${_artifact().artifactHash}',
    );
    await _tap(tester, open);
    await tester.pumpAndSettle();
    await _tap(tester, const Key('rebound25-artifact-cost-load'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('rebound25-artifact-cost-result')),
      findsOneWidget,
    );
    tester.widget<TextButton>(find.byKey(open)).onPressed!();
    await tester.idle();
    await tester.pump();
    expect(
      find.byKey(const Key('rebound25-artifact-cost-result')),
      findsNothing,
    );
    expect(service.costCalls, 1);
  });

  testWidgets(
    'immediate same-artifact reload clears dropdown state without an intermediate frame',
    (tester) async {
      _owner(1);
      final service = _Artifacts()..includeComparison = true;
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      final open = ValueKey(
        'rebound25-artifact-open-${_artifact().artifactHash}',
      );
      await _tap(tester, open);
      await tester.pumpAndSettle();
      final selector = find.byKey(
        const Key('rebound25-artifact-compare-select'),
      );
      Finder dropdown() => find.descendant(
        of: selector,
        matching: find.byType(DropdownButton<String>),
      );
      // Go through the actual dropdown's callback, which changes FormFieldState
      // before notifying the parent. Calling the outer onChanged misses that state.
      tester.widget<DropdownButton<String>>(dropdown()).onChanged!(
        _otherArtifact().artifactHash,
      );
      await tester.pump();
      expect(
        tester.state<FormFieldState<String>>(selector).value,
        _otherArtifact().artifactHash,
      );
      expect(
        tester.widget<DropdownButton<String>>(dropdown()).value,
        _otherArtifact().artifactHash,
      );
      await _tap(tester, const Key('rebound25-artifact-compare-load'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('rebound25-artifact-compare-result')),
        findsOneWidget,
      );
      // The fake returns Future.value; idle drains microtasks without drawing the
      // transient state in which detail is null. The FormField stays mounted.
      tester.widget<TextButton>(find.byKey(open)).onPressed!();
      await tester.idle();
      await tester.pump();
      expect(tester.state<FormFieldState<String>>(selector).value, isNull);
      expect(tester.widget<DropdownButton<String>>(dropdown()).value, isNull);
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const Key('rebound25-artifact-compare-load')),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.byKey(const Key('rebound25-artifact-compare-result')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'comparison selects another owned entry, verifies its detail and supports retry',
    (tester) async {
      _owner(1);
      final service = _Artifacts()
        ..includeComparison = true
        ..failCompare = true;
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      await _tap(
        tester,
        ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
      );
      await tester.pumpAndSettle();
      expect(service.compareCalls, 0);
      final select = tester.widget<DropdownButtonFormField<String>>(
        find.byKey(const Key('rebound25-artifact-compare-select')),
      );
      final menu = tester.widget<DropdownButton<String>>(
        find.descendant(
          of: find.byKey(const Key('rebound25-artifact-compare-select')),
          matching: find.byType(DropdownButton<String>),
        ),
      );
      expect(menu.items!.length, 1);
      expect(menu.items!.single.value, _otherArtifact().artifactHash);
      select.onChanged!(_otherArtifact().artifactHash);
      await tester.pump();
      await _tap(tester, const Key('rebound25-artifact-compare-load'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('rebound25-artifact-compare-error')),
        findsOneWidget,
      );
      await _tap(tester, const Key('rebound25-artifact-compare-load'));
      await tester.pumpAndSettle();
      expect(service.compareCalls, 2);
      expect(service.gets, 3);
      expect(
        find.byKey(const Key('rebound25-artifact-compare-result')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Capital y exposición no comparables'),
        findsOneWidget,
      );
      expect(
        find.textContaining('supuestos de costes son diferentes'),
        findsOneWidget,
      );
      expect(
        find.textContaining('unidades por posición son diferentes'),
        findsOneWidget,
      );
    },
  );
  for (final ownerChange in [true, false]) {
    testWidgets(
      'comparison result discarded after ${ownerChange ? 'owner change' : 'same detail reload'}',
      (tester) async {
        _owner(1);
        final pending = Completer<Rebound25ClosedTradeComparison>();
        final service = _Artifacts()
          ..includeComparison = true
          ..pendingComparison = pending.future;
        await tester.pumpWidget(
          _surface(Rebound25ArtifactHistoryPanel(service: service)),
        );
        await _tap(tester, const Key('rebound25-artifact-history-load'));
        await tester.pumpAndSettle();
        final open = ValueKey(
          'rebound25-artifact-open-${_artifact().artifactHash}',
        );
        await _tap(tester, open);
        await tester.pumpAndSettle();
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const Key('rebound25-artifact-compare-select')),
            )
            .onChanged!(_otherArtifact().artifactHash);
        await tester.pump();
        await _tap(tester, const Key('rebound25-artifact-compare-load'));
        await tester.pump();
        if (ownerChange) {
          _owner(2);
          await tester.pump();
        } else {
          await _tap(tester, open);
          await tester.pump();
        }
        final complete = await _Artifacts().compareClosedTradeRisk(
          _artifact(),
          _otherArtifact(),
        );
        pending.complete(complete);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('rebound25-artifact-compare-result')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('rebound25-artifact-compare-loading')),
          findsNothing,
        );
      },
    );
  }

  testWidgets(
    'risk is explicit, retryable and labelled as closed artificial trades',
    (tester) async {
      _owner(1);
      final service = _Artifacts()..failRisk = true;
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      await _tap(
        tester,
        ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
      );
      await tester.pumpAndSettle();
      expect(service.riskCalls, 0);
      await _tap(tester, const Key('rebound25-artifact-risk-load'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('rebound25-artifact-risk-error')),
        findsOneWidget,
      );
      await _tap(tester, const Key('rebound25-artifact-risk-load'));
      await tester.pumpAndSettle();
      expect(service.riskCalls, 2);
      expect(
        find.byKey(const Key('rebound25-artifact-risk-result')),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Excluye posiciones abiertas y movimientos intradiarios',
        ),
        findsOneWidget,
      );
    },
  );
  for (final changeOwner in [true, false]) {
    testWidgets(
      'late risk ignored after ${changeOwner ? 'owner change' : 'same artifact reload'}',
      (tester) async {
        _owner(1);
        final pending = Completer<Rebound25ClosedTradeRisk>();
        final service = _Artifacts()..pendingRisk = pending.future;
        await tester.pumpWidget(
          _surface(Rebound25ArtifactHistoryPanel(service: service)),
        );
        await _tap(tester, const Key('rebound25-artifact-history-load'));
        await tester.pumpAndSettle();
        final open = ValueKey(
          'rebound25-artifact-open-${_artifact().artifactHash}',
        );
        await _tap(tester, open);
        await tester.pumpAndSettle();
        await _tap(tester, const Key('rebound25-artifact-risk-load'));
        if (changeOwner) {
          _owner(2);
          await tester.pump();
        } else {
          await _tap(tester, open);
          await tester.pump();
        }
        final completed = await _Artifacts().loadClosedTradeRisk(_artifact());
        pending.complete(completed);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('rebound25-artifact-risk-result')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('rebound25-artifact-risk-loading')),
          findsNothing,
        );
      },
    );
  }

  testWidgets(
    'load more retains entries and retries identical cursor after failure',
    (tester) async {
      _owner(1);
      final service = _Artifacts()
        ..paginated = true
        ..failMore = true;
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      await _tap(tester, const Key('rebound25-artifact-history-more'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rebound25-artifact-error')), findsOneWidget);
      expect(
        find.byKey(
          ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
        ),
        findsOneWidget,
      );
      await _tap(tester, const Key('rebound25-artifact-history-more'));
      await tester.pumpAndSettle();
      expect(service.cursors, [
        null,
        _artifact().artifactHash,
        _artifact().artifactHash,
      ]);
      expect(
        find.byKey(ValueKey('rebound25-artifact-open-${'f' * 64}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('rebound25-artifact-history-more')),
        findsNothing,
      );
      expect(find.byKey(const Key('rebound25-artifact-error')), findsNothing);
    },
  );
  testWidgets('late next page is discarded when owner changes', (tester) async {
    _owner(1);
    final pending = Completer<Rebound25ArtifactPage>();
    final service = _Artifacts()
      ..paginated = true
      ..pendingMore = pending.future;
    await tester.pumpWidget(
      _surface(Rebound25ArtifactHistoryPanel(service: service)),
    );
    await _tap(tester, const Key('rebound25-artifact-history-load'));
    await tester.pumpAndSettle();
    await _tap(tester, const Key('rebound25-artifact-history-more'));
    _owner(2);
    await tester.pump();
    pending.complete(Rebound25ArtifactPage(items: [_artifact()]));
    await tester.pumpAndSettle();
    expect(
      find.byKey(
        ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(const Key('rebound25-artifact-history-more')),
      findsNothing,
    );
  });

  setUp(() => AuthSession.instance.clear());
  tearDown(() => AuthSession.instance.clear());
  testWidgets(
    'guest cannot read private artifacts and opening the surface never loads automatically',
    (tester) async {
      final service = _Artifacts();
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      expect(
        find.byKey(const Key('rebound25-artifact-auth-required')),
        findsOneWidget,
      );
      expect(service.lists, 0);
      expect(service.gets, 0);
      service.dispose();
    },
  );
  testWidgets(
    'explicit private history loading and opening displays separate simulated accounting',
    (tester) async {
      _owner(1);
      final service = _Artifacts();
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      expect(service.lists, 0);
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      await _tap(
        tester,
        ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('rebound25-artifact-detail')),
        findsOneWidget,
      );
      expect(find.textContaining('no existía en el corte'), findsOneWidget);
      expect(find.textContaining('separada de tus posiciones'), findsOneWidget);
      expect(find.textContaining('PnL simulado'), findsOneWidget);
      expect(service.gets, 1);
      service.dispose();
    },
  );
  testWidgets(
    'private index failure is visible and can be retried without Portfolio writes',
    (tester) async {
      _owner(1);
      final service = _Artifacts()..failList = true;
      await tester.pumpWidget(
        _surface(Rebound25ArtifactHistoryPanel(service: service)),
      );
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rebound25-artifact-error')), findsOneWidget);
      await _tap(tester, const Key('rebound25-artifact-history-load'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rebound25-artifact-error')), findsNothing);
      expect(service.lists, 2);
      expect(service.saves, 0);
      service.dispose();
    },
  );
  testWidgets('account changes discard late private artifact detail', (
    tester,
  ) async {
    _owner(1);
    final service = _Artifacts();
    final pending = Completer<Rebound25Artifact>();
    service.pendingGet = pending.future;
    await tester.pumpWidget(
      _surface(Rebound25ArtifactHistoryPanel(service: service)),
    );
    await _tap(tester, const Key('rebound25-artifact-history-load'));
    await tester.pumpAndSettle();
    await _tap(
      tester,
      ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
    );
    _owner(2);
    await tester.pump();
    pending.complete(_artifact());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rebound25-artifact-detail')), findsNothing);
    expect(
      find.byKey(
        ValueKey('rebound25-artifact-open-${_artifact().artifactHash}'),
      ),
      findsNothing,
    );
    service.dispose();
  });
  testWidgets('Lab persistence is explicit and blocks duplicate saves', (
    tester,
  ) async {
    _owner(1);
    final service = _Artifacts();
    final research = _Research();
    final pending = Completer<Rebound25Artifact>();
    service.pendingSave = pending.future;
    await tester.pumpWidget(
      _surface(
        Rebound25ResearchPanel(service: research, artifactService: service),
      ),
    );
    await _tap(tester, const Key('rebound25-run'));
    await tester.pumpAndSettle();
    expect(service.saves, 0);
    await _tap(tester, const Key('rebound25-artifact-save'));
    await _tap(tester, const Key('rebound25-artifact-save'));
    expect(service.saves, 1);
    pending.complete(_artifact());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rebound25-artifact-saved')), findsOneWidget);
    expect(service.lists, 0);
    service.dispose();
    research.dispose();
  });
  testWidgets('late save result is hidden after changing account', (
    tester,
  ) async {
    _owner(1);
    final service = _Artifacts();
    final research = _Research();
    final pending = Completer<Rebound25Artifact>();
    service.pendingSave = pending.future;
    await tester.pumpWidget(
      _surface(
        Rebound25ResearchPanel(service: research, artifactService: service),
      ),
    );
    await _tap(tester, const Key('rebound25-run'));
    await tester.pumpAndSettle();
    await _tap(tester, const Key('rebound25-artifact-save'));
    _owner(2);
    await tester.pump();
    pending.complete(_artifact());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rebound25-artifact-saved')), findsNothing);
    service.dispose();
    research.dispose();
  });
}
