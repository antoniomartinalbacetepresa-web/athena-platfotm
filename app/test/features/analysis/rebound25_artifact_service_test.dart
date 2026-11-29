import 'dart:async';
import 'dart:convert';

import 'package:app/features/analysis/services/rebound25_artifact_service.dart';
import 'package:app/features/analysis/services/rebound25_research_service.dart';
import 'package:app/features/auth/models/auth_account.dart';
import 'package:app/features/auth/services/auth_session.dart';
import 'package:app/features/auth/services/auth_token_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../fixtures/rebound25_artifact_fixture.dart';

class _Store implements AuthTokenStore {
  @override
  Future<String?> readAccessToken() async => null;
  @override
  Future<void> writeAccessToken(String token) async {}
  @override
  Future<void> deleteAccessToken() async {}
}

void _owner(AuthSession session, int id) {
  final now = DateTime.now().toUtc();
  session.establish(
    accessToken: 'fixture-$id',
    account: AuthAccount(
      id: id,
      email: '$id@example.invalid',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
}

Map<String, dynamic> _data() =>
    (jsonDecode(rebound25ArtifactFixture) as Map<String, dynamic>)['data']
        as Map<String, dynamic>;
String _fingerprint(Map<String, dynamic> data) =>
    (data['result'] as Map)['resultFingerprint'] as String;
http.Response _response(Map<String, dynamic> data) =>
    http.Response(jsonEncode({'data': data}), 200);
Map<String, dynamic> _index(Map<String, dynamic> detail) => {
  ...detail,
  'metadataOnly': true,
  'readOnly': true,
  'returnedCount': 1,
  'limit': 20,
  'hasMore': false,
  'nextCursor': null,
  'items': [
    {
      'artifactHash': detail['artifactHash'],
      'fixtureId': detail['fixtureId'],
      'createdAt': detail['createdAt'],
    },
  ],
};
Rebound25Artifact _riskArtifact() {
  final data = _data();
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

Map<String, dynamic> _riskData() {
  final artifact = _riskArtifact(), data = _data();
  return {
    ...data,
    'schema': 'athena.synthetic-closed-trade-risk.v1',
    'resultFingerprint': artifact.result.resultFingerprint,
    'instrumentId': artifact.result.instrumentId,
    'currency': artifact.result.currency,
    'availableAt': artifact.createdAt.toIso8601String(),
    'seriesAsOf': (data['result'] as Map)['asOf'],
    'reportGeneratedAt': DateTime.now().toUtc().toIso8601String(),
    'availabilityBasis': 'artifact_created_at_not_report_generation',
    'basis': 'closed_trade_net_pnl_excludes_open_positions',
    'grossAmountsBasis': 'positive_and_absolute_negative_net_pnl_after_costs',
    'closedTradeCount': 1,
    'winCount': 0,
    'lossCount': 1,
    'flatCount': 0,
    'grossProfit': 0.0,
    'grossLoss': -artifact.result.totalNetPnl,
    'totalNetPnl': artifact.result.totalNetPnl,
    'maxClosedTradeDrawdown': -artifact.result.totalNetPnl,
    'profitFactor': 0.0,
    'winRate': 0.0,
    'capitalNormalized': false,
    'fullEquityDrawdownAvailable': false,
  };
}

Rebound25Artifact _comparisonRight() {
  final left = _riskArtifact();
  return Rebound25Artifact(
    artifactHash: 'f' * 64,
    createdAt: left.createdAt,
    result: left.result,
    parameters: left.parameters,
  );
}

Map<String, dynamic> _comparisonData() {
  final left = _riskData(), right = _riskData();
  right['artifactHash'] = 'f' * 64;
  return {
    ..._data(),
    'schema': 'athena.synthetic-closed-trade-comparison.v1',
    'basis': 'same_server_fixture_closed_net_pnl_not_alpha',
    'left': left,
    'right': right,
    'deltaNetPnl': 0.0,
    'deltaMaxClosedTradeDrawdown': 0.0,
    'changedParameters': <String>[],
    'sameCostAssumptions': true,
    'samePositionUnits': true,
    'capitalAndExposureComparable': false,
    'strategyWinner': null,
    'reportGeneratedAt': DateTime.now().toUtc().toIso8601String(),
  };
}

Rebound25Artifact _changedComparisonRight() {
  final data = _data();
  (data['request'] as Map)['parameters']['minRelativeVolume'] = 0.001;
  (data['result'] as Map)['parameters']['min_relative_volume'] = 0.001;
  (data['result'] as Map)['parameterFingerprint'] = 'a' * 64;
  (data['result'] as Map)['resultFingerprint'] = 'b' * 64;
  return Rebound25Artifact(
    artifactHash: 'f' * 64,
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

Map<String, dynamic> _costData() {
  final artifact = _riskArtifact();
  return {
    ..._data(),
    'schema': 'athena.synthetic-rebound25-cost-sensitivity.v1',
    'resultFingerprint': artifact.result.resultFingerprint,
    'availableAt': artifact.createdAt.toIso8601String(),
    'seriesAsOf': artifact.seriesAsOf!.toIso8601String(),
    'reportGeneratedAt': DateTime.now().toUtc().toIso8601String(),
    'stressDefinition': 'multiply_commission_full_spread_slippage_only',
    'availabilityBasis': 'input_artifact_created_at_not_stress_report',
    'stressPrecommitted': false,
    'readOnly': true,
    'capitalNormalized': false,
    'fullEquityDrawdownAvailable': false,
    'strategyWinner': null,
    'scenarios': [
      for (final multiplier in [1, 2, 4])
        {
          'multiplier': multiplier,
          'status': 'calculated',
          'costAssumptions': {
            for (final key in ['commission_bps', 'spread_bps', 'slippage_bps'])
              key: (artifact.parameters[key] as num) * multiplier,
          },
          'resultFingerprint': multiplier == 1
              ? artifact.result.resultFingerprint
              : (multiplier == 2 ? 'a' : 'b') * 64,
          'closedTradeCount': artifact.result.tradeCount,
          'totalNetPnl': artifact.result.totalNetPnl * multiplier,
          'maxClosedTradeDrawdown': -artifact.result.totalNetPnl * multiplier,
          'deltaNetPnlFromBaseline':
              artifact.result.totalNetPnl * (multiplier - 1),
        },
    ],
  };
}

// Actual synthetic server recomputation with all three execution costs zero.
Rebound25Artifact _zeroCostArtifact() {
  final data = _data();
  final request = data['request'] as Map<String, dynamic>;
  for (final key in ['commissionBps', 'spreadBps', 'slippageBps']) {
    (request['parameters'] as Map)[key] = 0.0;
  }
  final result = jsonDecode(
    r'''{"schema":"athena.synthetic-rebound-backtest.v1","parameters":{"take_profit_pct":2.0,"stop_loss_pct":1.0,"max_holding_sessions":5,"commission_bps":0.0,"spread_bps":0.0,"slippage_bps":0.0,"order_units":1.0,"min_average_volume":1.0,"max_volume_participation":0.01,"min_relative_volume":0.0,"lookback_sessions":25,"min_rebound_pct":1.0,"max_confirmation_sessions":3,"version":"rebound25-synthetic-v1"},"outputRevision":"1.1-buy-and-hold-reporting","parameterFingerprint":"56906f293f98631d2dbd4e73fa30d417c0acde83829ecdaaaef45655f11540d6","inputFingerprint":"e216b5e9aac83f7fc254a923347d058865be39776a3f5abd757adc9d54a51633","instrumentId":"SYNTHETIC-LAB-25","currency":"USD","asOf":"2026-02-09T18:00:00+00:00","precommittedAt":"2026-01-26T08:00:00+00:00","precommitBasis":"caller_declared_not_immutable_attestation","calendarBasis":"caller_supplied_sessions_not_exchange_attested","evidenceKind":"synthetic_fixture","signals":[{"session":"2026-01-26","decisionAt":"2026-01-26T18:00:00+00:00","priorLow":99.0,"referenceSessionCount":25,"breachClose":95.0,"confirmationThreshold":95.95,"relativeVolume":2.0,"outcome":"next_open_simulated_entry","confirmationSession":"2026-01-27","confirmationDecisionAt":"2026-01-27T18:00:00+00:00","confirmationClose":97.0}],"trades":[{"signalSession":"2026-01-26","entrySession":"2026-01-28","exitSession":"2026-01-28","holdingSessions":1,"decisionAt":"2026-01-27T18:00:00+00:00","breachDecisionAt":"2026-01-26T18:00:00+00:00","confirmationSession":"2026-01-27","confirmationDecisionAt":"2026-01-27T18:00:00+00:00","entryAt":"2026-01-28T09:00:00+00:00","exitEvidenceAvailableAt":"2026-01-28T18:00:00+00:00","entryPrice":97.0,"exitPrice":96.03,"units":1.0,"grossPnl":-0.9699999999999989,"spreadAndSlippageCost":0.0,"commissionCost":0.0,"netPnl":-0.9699999999999989,"netReturnPct":-0.9999999999999988,"exitReason":"stop_first_ambiguous_daily_bar"}],"abstentions":[],"openPosition":null,"pendingHypothesis":null,"totalNetPnl":-0.9699999999999989,"closedTradeCount":1,"positionModel":"one_long_position_fixed_units_no_leverage","fillModel":"confirmed_rebound_then_next_open_daily_ohlc_exit_stop_first_if_ambiguous","thresholdBasis":"unadjusted_next_open_before_costs","commissionTreatment":"per_side_executed_notional","spreadTreatment":"half_configured_full_spread_per_side","volumeBasis":"breach_rvol_and_confirmation_volume_known_before_entry_not_entry_session_volume","productionEligible":false,"historicalPointInTimeEligible":false,"outOfSampleValidated":false,"automaticTrading":false,"ordersEnabled":false,"advisoryStatus":"no_advice","warnings":["Synthetic hypothesis only; no investment-performance claim.","Daily OHLC does not establish intraday path, actual fills or exit liquidity.","No survivorship-safe universe, independent calendar or OOS acceptance is established.","Open positions are not silently closed or counted as realized profits."],"benchmark":{"schema":"athena.synthetic-buy-and-hold-benchmark.v1","policy":"unconditional_first_evaluation_open_to_last_observed_close_mark","evaluationStartSession":"2026-01-26","entryAt":"2026-01-26T09:00:00+00:00","evaluationEndSession":"2026-02-09","lastMarkAt":"2026-02-09T17:00:00+00:00","lastMarkAvailableAt":"2026-02-09T18:00:00+00:00","lastMarkPrice":100.0,"units":1.0,"evaluationSessionCount":15,"exposedSessionCount":15,"exposureUnitSessions":15.0,"costParameters":{"commission_bps":0.0,"spread_bps":0.0,"slippage_bps":0.0},"realizedNetPnl":0.0,"positionClosed":false,"evidenceKind":"synthetic_fixture","performanceValidated":false,"entryBasePrice":98.0,"entryPrice":98.0,"entryCapitalRequired":98.0,"grossMarkToMarketPnl":2.0,"entrySpreadAndSlippageCost":0.0,"entryCommissionCost":0.0,"netMarkToMarketPnlBeforeExitCosts":2.0,"hypotheticalLiquidation":{"exitPrice":100.0,"exitCommissionCost":0.0,"exitSpreadAndSlippageCost":0.0,"totalCommissionCost":0.0,"totalSpreadAndSlippageCost":0.0,"netPnlAfterAllCosts":2.0,"isRealized":false}},"strategyAccounting":{"realizedNetPnl":-0.9699999999999989,"openNetMarkToMarketPnlBeforeExitCosts":0.0,"combinedPnlBeforeOpenExitCosts":-0.9699999999999989,"hypotheticalEndLiquidationNetPnlAfterAllCosts":-0.9699999999999989,"closedTradeCommissionCost":0.0,"closedTradeSpreadAndSlippageCost":0.0,"openEntryCommissionCost":0.0,"openEntrySpreadAndSlippageCost":0.0,"openHypotheticalLiquidation":null,"exposedSessionCount":1,"exposureUnitSessions":1.0},"benchmarkComparison":{"basis":"fixed_units_descriptive_pnl_not_common_capital_or_exposure_normalized","identicalConfiguredUnits":true,"identicalPerSideCostParameters":true,"comparableByInitialCapital":false,"comparableByExposure":false,"outperformanceClaimed":false,"markToMarketPnlDifferenceBeforeOpenExitCosts":-2.969999999999999,"hypotheticalLiquidationPnlDifferenceAfterAllCosts":-2.969999999999999,"exposureBasis":"count_of_sessions_with_position_not_intraday_duration","warnings":["Identical units and cost rules do not imply identical funding or market exposure.","Benchmark mark-to-market is unrealized; terminal liquidation is hypothetical.","PnL differences are not excess returns, alpha or validated investment performance.","Buy-and-hold is an unconditional price baseline, not a liquidity-eligible strategy signal."]},"resultFingerprint":"def05d0af21554432eb9e834bccfd315ed5394ce95fc3601a14ce8043a1f4ec8"}''',
  ) as Map<String, dynamic>;
  return Rebound25Artifact(
    artifactHash: data['artifactHash'] as String,
    createdAt: DateTime.parse(data['createdAt'] as String),
    seriesAsOf: DateTime.parse(result['asOf'] as String),
    parameters: Map<String, dynamic>.unmodifiable(
      result['parameters'] as Map<String, dynamic>,
    ),
    result: Rebound25ResearchResult.fromJson(result, request: request),
  );
}

Map<String, dynamic> _zeroCostData() {
  final artifact = _zeroCostArtifact(), data = _costData();
  data['resultFingerprint'] = artifact.result.resultFingerprint;
  data['scenarios'] = [
    for (final multiplier in [1, 2, 4])
      {
        'multiplier': multiplier,
        'status': 'calculated',
        'costAssumptions': {
          'commission_bps': 0.0,
          'spread_bps': 0.0,
          'slippage_bps': 0.0,
        },
        'resultFingerprint': artifact.result.resultFingerprint,
        'closedTradeCount': artifact.result.tradeCount,
        'totalNetPnl': artifact.result.totalNetPnl,
        'maxClosedTradeDrawdown': artifact.result.totalNetPnl < 0
            ? -artifact.result.totalNetPnl
            : 0.0,
        'deltaNetPnlFromBaseline': 0.0,
      },
  ];
  return data;
}

void main() {
  for (final defect in ['none', 'unavailable', 'fingerprint', 'pnl', 'count']) {
    test('zero costs enforce unchanged calculations: $defect', () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final service = Rebound25ArtifactService(
        session: session,
        client: MockClient((request) async {
          final data = _zeroCostData(),
              rows = _zeroCostData()['scenarios'] as List;
          if (defect == 'unavailable') {
            rows[1] = {
              'multiplier': 2,
              'status': 'unavailable',
              'reason': 'invalid_stressed_cost_assumptions',
            };
          }
          if (defect == 'fingerprint') {
            (rows[1] as Map)['resultFingerprint'] = 'f' * 64;
          }
          if (defect == 'pnl') {
            (rows[1] as Map)['totalNetPnl'] = 100;
            (rows[1] as Map)['deltaNetPnlFromBaseline'] =
                100 - _zeroCostArtifact().result.totalNetPnl;
          }
          if (defect == 'count') {
            (rows[1] as Map)['closedTradeCount'] = 0;
          }
          data['scenarios'] = rows;
          return _response(data);
        }),
      );
      if (defect == 'none') {
        final report = await service.loadCostSensitivity(_zeroCostArtifact());
        expect(
          report.scenarios.every(
            (row) => row.calculated && row.deltaNetPnlFromBaseline == 0,
          ),
          isTrue,
        );
      } else {
        await expectLater(
          service.loadCostSensitivity(_zeroCostArtifact()),
          throwsFormatException,
        );
      }
    });
  }

  test('cost sensitivity validates baseline, ordered scenarios and derived full-spread costs', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final service = Rebound25ArtifactService(
      session: session,
      client: MockClient((request) async {
        expect(
          request.url.path.endsWith(
            '/${_riskArtifact().artifactHash}/cost-sensitivity',
          ),
          isTrue,
        );
        expect(request.followRedirects, isFalse);
        return _response(_costData());
      }),
    );
    final report = await service.loadCostSensitivity(_riskArtifact());
    expect(report.scenarios.map((row) => row.multiplier), [1, 2, 4]);
    expect(
      report.scenarios.first.totalNetPnl,
      _riskArtifact().result.totalNetPnl,
    );
    expect(report.scenarios.last.costAssumptions['spread_bps'], 40);
    expect(() => report.scenarios.clear(), throwsUnsupportedError);
  });
  test('unavailable stressed scenarios remain explicitly unavailable with no invented metrics', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final service = Rebound25ArtifactService(
      session: session,
      client: MockClient((request) async {
        final data = _costData(), rows = _costData()['scenarios'] as List;
        for (final index in [1, 2]) {
          rows[index] = {
            'multiplier': [1, 2, 4][index],
            'status': 'unavailable',
            'reason': 'invalid_stressed_cost_assumptions',
          };
        }
        data['scenarios'] = rows;
        return _response(data);
      }),
    );
    final result = await service.loadCostSensitivity(_riskArtifact());
    expect(result.scenarios[1].calculated, isFalse);
    expect(result.scenarios[1].totalNetPnl, isNull);
    expect(result.scenarios[2].deltaNetPnlFromBaseline, isNull);
  });
  for (final defect in [
    'schema',
    'hash',
    'fingerprint',
    'fixture',
    'available',
    'series',
    'generated',
    'readOnly',
    'winner',
    'orders',
    'capital',
    'fullEquity',
    'countScenarios',
    'availabilityBasis',
    'stressPrecommitted',
    'order',
    'baselineFingerprint',
    'baselineCount',
    'baselineNet',
    'delta',
    'costs',
    'missingCost',
    'negativeCost',
    'stressedFingerprint',
    'stressedDrawdown',
    'stressedNumber',
    'status',
    'unavailableBaseline',
    'unavailableExtra',
    'unavailableReason',
  ]) {
    test('cost sensitivity fails closed for $defect', () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final service = Rebound25ArtifactService(
        session: session,
        client: MockClient((request) async {
          final data = _costData(), rows = _costData()['scenarios'] as List;
          if (defect == 'schema') {
            data['schema'] = 'other';
          }
          if (defect == 'availabilityBasis') {
            data['availabilityBasis'] = 'stress_available_at_input_time';
          }
          if (defect == 'stressPrecommitted') {
            data['stressPrecommitted'] = true;
          }
          if (defect == 'hash') {
            data['artifactHash'] = 'f' * 64;
          }
          if (defect == 'fingerprint') {
            data['resultFingerprint'] = 'f' * 64;
          }
          if (defect == 'fixture') {
            data['fixtureId'] = 'real-feed';
          }
          if (defect == 'available') {
            data['availableAt'] = DateTime.now().toUtc().toIso8601String();
          }
          if (defect == 'series') {
            data['seriesAsOf'] = '2026-02-08T18:00:00Z';
          }
          if (defect == 'generated') {
            data['reportGeneratedAt'] = '2026-02-01T00:00:00Z';
          }
          if (defect == 'readOnly') {
            data['readOnly'] = false;
          }
          if (defect == 'winner') {
            data['strategyWinner'] = 1;
          }
          if (defect == 'orders') {
            data['ordersEnabled'] = true;
          }
          if (defect == 'capital') {
            data['capitalNormalized'] = true;
          }
          if (defect == 'fullEquity') {
            data['fullEquityDrawdownAvailable'] = true;
          }
          if (defect == 'countScenarios') {
            rows.removeLast();
          }
          if (defect == 'order') {
            (rows[1] as Map)['multiplier'] = 4;
          }
          if (defect == 'baselineFingerprint') {
            (rows[0] as Map)['resultFingerprint'] = 'f' * 64;
          }
          if (defect == 'baselineCount') {
            (rows[0] as Map)['closedTradeCount'] = 2;
          }
          if (defect == 'baselineNet') {
            (rows[0] as Map)['totalNetPnl'] = 1;
          }
          if (defect == 'delta') {
            (rows[1] as Map)['deltaNetPnlFromBaseline'] = 1;
          }
          if (defect == 'costs') {
            (rows[1] as Map)['costAssumptions']['spread_bps'] = 10;
          }
          if (defect == 'missingCost') {
            ((rows[1] as Map)['costAssumptions'] as Map).remove(
              'commission_bps',
            );
          }
          if (defect == 'negativeCost') {
            (rows[1] as Map)['costAssumptions']['slippage_bps'] = -1;
          }
          if (defect == 'stressedFingerprint') {
            (rows[1] as Map)['resultFingerprint'] = 'not-a-hash';
          }
          if (defect == 'stressedDrawdown') {
            (rows[1] as Map)['maxClosedTradeDrawdown'] = -1;
          }
          if (defect == 'stressedNumber') {
            (rows[1] as Map)['totalNetPnl'] = 'NaN';
          }
          if (defect == 'status') {
            (rows[1] as Map)['status'] = 'pending';
          }
          if (defect.startsWith('unavailable')) {
            final index = defect == 'unavailableBaseline' ? 0 : 1;
            rows[index] = {
              'multiplier': [1, 2, 4][index],
              'status': 'unavailable',
              'reason': 'invalid_stressed_cost_assumptions',
            };
            if (defect == 'unavailableExtra') {
              (rows[index] as Map)['totalNetPnl'] = 0;
            }
            if (defect == 'unavailableReason') {
              (rows[index] as Map)['reason'] = 'unverified';
            }
          }
          data['scenarios'] = rows;
          return _response(data);
        }),
      );
      await expectLater(
        service.loadCostSensitivity(_riskArtifact()),
        throwsFormatException,
      );
    });
  }
  test(
    'cost sensitivity rejects changed authority and anonymous calls',
    () async {
      final session = AuthSession.forTesting(_Store());
      var calls = 0;
      final service = Rebound25ArtifactService(
        session: session,
        client: MockClient((request) async {
          calls++;
          _owner(session, 2);
          return _response(_costData());
        }),
      );
      await expectLater(
        service.loadCostSensitivity(_riskArtifact()),
        throwsStateError,
      );
      expect(calls, 0);
      _owner(session, 1);
      await expectLater(
        service.loadCostSensitivity(_riskArtifact()),
        throwsStateError,
      );
      expect(calls, 1);
    },
  );

  test('comparison verifies changed protocol keys against both reviewed configurations', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final right = _changedComparisonRight();
    final service = Rebound25ArtifactService(
      session: session,
      client: MockClient((request) async {
        final data = _comparisonData();
        (data['right'] as Map)['resultFingerprint'] =
            right.result.resultFingerprint;
        data['changedParameters'] = ['min_relative_volume'];
        return _response(data);
      }),
    );
    final result = await service.compareClosedTradeRisk(_riskArtifact(), right);
    expect(result.changedParameters, ['min_relative_volume']);
    expect(result.leftParameters['min_relative_volume'], 0);
    expect(result.rightParameters['min_relative_volume'], 0.001);
    expect(
      () => result.rightParameters['min_relative_volume'] = 10,
      throwsUnsupportedError,
    );
  });

  test('comparison binds both private artificial artifacts without selecting a winner', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final service = Rebound25ArtifactService(
      session: session,
      client: MockClient((request) async {
        expect(
          request.url.path.endsWith(
            '/${_riskArtifact().artifactHash}/compare/${'f' * 64}',
          ),
          isTrue,
        );
        expect(request.followRedirects, isFalse);
        return _response(_comparisonData());
      }),
    );
    final comparison = await service.compareClosedTradeRisk(
      _riskArtifact(),
      _comparisonRight(),
    );
    expect(comparison.deltaNetPnl, 0);
    expect(comparison.changedParameters, isEmpty);
    expect(comparison.sameCostAssumptions, isTrue);
  });
  for (final defect in [
    'schema',
    'winner',
    'capital',
    'delta',
    'drawdown',
    'nestedOwner',
    'nestedIdentity',
    'seriesCutoff',
    'costs',
    'units',
    'parameters',
    'parameterOrder',
    'time',
    'extreme',
  ]) {
    test(
      'comparison rejects $defect without accepting contradictory metrics',
      () async {
        final session = AuthSession.forTesting(_Store());
        _owner(session, 1);
        final service = Rebound25ArtifactService(
          session: session,
          client: MockClient((request) async {
            final data = _comparisonData();
            if (defect == 'schema') {
              data['schema'] = 'future';
            }
            if (defect == 'winner') {
              data['strategyWinner'] = 'right';
            }
            if (defect == 'capital') {
              data['capitalAndExposureComparable'] = true;
            }
            if (defect == 'delta') {
              data['deltaNetPnl'] = 1;
            }
            if (defect == 'drawdown') {
              data['deltaMaxClosedTradeDrawdown'] = 1;
            }
            if (defect == 'nestedOwner') {
              (data['right'] as Map)['ownerBindingVerified'] = false;
            }
            if (defect == 'nestedIdentity') {
              (data['right'] as Map)['artifactHash'] =
                  _riskArtifact().artifactHash;
            }
            if (defect == 'seriesCutoff') {
              (data['right'] as Map)['seriesAsOf'] = '2026-02-08T18:00:00Z';
            }
            if (defect == 'costs') {
              data['sameCostAssumptions'] = false;
            }
            if (defect == 'units') {
              data['samePositionUnits'] = false;
            }
            if (defect == 'parameters') {
              data['changedParameters'] = ['unexpectedParameter'];
            }
            if (defect == 'parameterOrder') {
              data['changedParameters'] = ['take_profit_pct', 'commission_bps'];
            }
            if (defect == 'time') {
              data['reportGeneratedAt'] = '2026-01-01T00:00:00Z';
            }
            if (defect == 'extreme') {
              data['deltaNetPnl'] = 1.7976931348623157e308;
            }
            return _response(data);
          }),
        );
        await expectLater(
          service.compareClosedTradeRisk(_riskArtifact(), _comparisonRight()),
          throwsFormatException,
        );
      },
    );
  }
  test(
    'comparison rejects authority switch and identical selected artifact',
    () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      var calls = 0;
      final service = Rebound25ArtifactService(
        session: session,
        client: MockClient((request) async {
          calls++;
          _owner(session, 2);
          return _response(_comparisonData());
        }),
      );
      await expectLater(
        service.compareClosedTradeRisk(_riskArtifact(), _riskArtifact()),
        throwsFormatException,
      );
      expect(calls, 0);
      await expectLater(
        service.compareClosedTradeRisk(_riskArtifact(), _comparisonRight()),
        throwsStateError,
      );
      expect(calls, 1);
    },
  );

  test('closed trade risk is authenticated and bound to the stored artificial calculation', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final artifact = _riskArtifact();
    final service = Rebound25ArtifactService(
      session: session,
      client: MockClient((request) async {
        expect(
          request.url.path.endsWith(
            '/${artifact.artifactHash}/closed-trade-risk',
          ),
          isTrue,
        );
        expect(request.headers['Authorization'], 'Bearer fixture-1');
        return _response(_riskData());
      }),
    );
    final risk = await service.loadClosedTradeRisk(artifact);
    expect(risk.lossCount, 1);
    expect(risk.maxClosedTradeDrawdown, -artifact.result.totalNetPnl);
    expect(risk.winRate, 0);
    expect(risk.currency, 'USD');
  });
  for (final field in [
    'schema',
    'grossAmountsBasis',
    'artifactHash',
    'resultFingerprint',
    'instrumentId',
    'currency',
    'availableAt',
    'seriesAsOf',
    'reportGeneratedAt',
    'availabilityBasis',
    'closedTradeCount',
    'winCount',
    'grossLoss',
    'profitFactor',
    'winRate',
    'maxClosedTradeDrawdown',
    'capitalNormalized',
    'fullEquityDrawdownAvailable',
    'ordersEnabled',
  ]) {
    test('closed trade risk rejects corrupted $field', () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final data = _riskData();
      final changes = <String, dynamic>{
        'schema': 'future',
        'grossAmountsBasis': 'gross_before_costs',
        'artifactHash': 'f' * 64,
        'resultFingerprint': 'f' * 64,
        'instrumentId': 'REAL',
        'currency': 'EUR',
        'availableAt': DateTime.now().toUtc().toIso8601String(),
        'seriesAsOf': '2026-02-30T18:00:00Z',
        'reportGeneratedAt': '2026-02-01T00:00:00Z',
        'availabilityBasis': 'report_generated_at',
        'closedTradeCount': 2,
        'winCount': 1,
        'grossLoss': 0,
        'profitFactor': null,
        'winRate': 1,
        'maxClosedTradeDrawdown': -1,
        'capitalNormalized': true,
        'fullEquityDrawdownAvailable': true,
        'ordersEnabled': true,
      };
      data[field] = changes[field];
      final service = Rebound25ArtifactService(
        session: session,
        client: MockClient((_) async => _response(data)),
      );
      await expectLater(
        service.loadClosedTradeRisk(_riskArtifact()),
        throwsFormatException,
      );
    });
  }
  test('risk response from previous authority is rejected', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final service = Rebound25ArtifactService(
      session: session,
      client: MockClient((_) async {
        _owner(session, 2);
        return _response(_riskData());
      }),
    );
    await expectLater(
      service.loadClosedTradeRisk(_riskArtifact()),
      throwsStateError,
    );
  });

  test(
    'keyset pages bind cursor to final item and authenticate each page',
    () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final first = _data();
      final hash = first['artifactHash'] as String;
      final secondHash = 'f' * 64;
      var calls = 0;
      final service = Rebound25ArtifactService(
        session: session,
        client: MockClient((request) async {
          calls++;
          final page = _index(first);
          if (calls == 1) {
            expect(request.url.queryParameters, {'limit': '20'});
            page['hasMore'] = true;
            page['nextCursor'] = hash;
          } else {
            expect(request.url.queryParameters['before'], hash);
            (page['items'] as List).single['artifactHash'] = secondHash;
            (page['items'] as List).single['createdAt'] = DateTime.parse(
              first['createdAt'] as String,
            ).subtract(const Duration(days: 1)).toIso8601String();
          }
          return _response(page);
        }),
      );
      final page1 = await service.listPage();
      expect(page1.nextCursor, hash);
      final page2 = await service.listPage(before: page1.nextCursor);
      expect(page2.items.single.artifactHash, secondHash);
      expect(page2.nextCursor, isNull);
      await expectLater(service.listPage(before: 'bad'), throwsFormatException);
      expect(calls, 2);
    },
  );
  for (final corruption in ['cursor', 'more', 'repeat', 'count', 'limit']) {
    test('keyset rejects inconsistent $corruption', () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final data = _data(), hash = _data()['artifactHash'] as String;
      final service = Rebound25ArtifactService(
        session: session,
        client: MockClient((request) async {
          final page = _index(data);
          if (corruption == 'cursor') {
            page['hasMore'] = true;
            page['nextCursor'] = 'f' * 64;
          }
          if (corruption == 'more') {
            page['hasMore'] = true;
          }
          if (corruption == 'count') {
            page['returnedCount'] = 2;
          }
          if (corruption == 'limit') {
            page['limit'] = 100;
          }
          return _response(page);
        }),
      );
      await expectLater(
        service.listPage(before: corruption == 'repeat' ? hash : null),
        throwsFormatException,
      );
    });
  }

  test('anonymous save and list fail before HTTP', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('{}', 200);
    });
    final service = Rebound25ArtifactService(
      client: client,
      session: AuthSession.forTesting(_Store()),
    );
    await expectLater(service.list(), throwsStateError);
    await expectLater(
      service.save(
        _data()['request'] as Map<String, dynamic>,
        expectedResultFingerprint: _fingerprint(_data()),
      ),
      throwsStateError,
    );
    expect(calls, 0);
    client.close();
  });
  test('save sends parameters only, coalesces concurrent calls and retrieves private artifact', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final data = _data(), pending = Completer<http.Response>();
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.method);
      expect(request.headers['Authorization'], 'Bearer fixture-1');
      if (request.method == 'POST') {
        expect(
          request.url.path,
          '/api/v1/research/strategies/rebound25/artifacts',
        );
        final body = jsonDecode(request.body) as Map;
        expect(body.keys.toSet(), {'fixtureId', 'parameters'});
        expect(body['fixtureId'], rebound25ServerFixtureId);
        return pending.future;
      }
      expect(request.url.path, endsWith('/${data['artifactHash']}'));
      return _response(data);
    });
    final service = Rebound25ArtifactService(client: client, session: session);
    final request = data['request'] as Map<String, dynamic>;
    final first = service.save(
      request,
      expectedResultFingerprint: _fingerprint(data),
    );
    final second = service.save(
      request,
      expectedResultFingerprint: _fingerprint(data),
    );
    expect(identical(first, second), true);
    pending.complete(_response(data));
    final saved = await first;
    await second;
    expect(saved.artifactHash, data['artifactHash']);
    expect(saved.result.resultFingerprint, _fingerprint(data));
    expect(calls, ['POST', 'GET']);
    client.close();
  });
  test('uncertain retry preserves the original parameter body despite caller mutation', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final data = _data();
    final bodies = <String>[];
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return _response(data);
      }
      bodies.add(request.body);
      if (bodies.length == 1) {
        throw http.ClientException('Synthetic interruption');
      }
      return _response(data);
    });
    final service = Rebound25ArtifactService(client: client, session: session);
    final request = data['request'] as Map<String, dynamic>;
    final expected = _fingerprint(data);
    await expectLater(
      service.save(request, expectedResultFingerprint: expected),
      throwsA(isA<http.ClientException>()),
    );
    (request['parameters'] as Map)['takeProfitPct'] = 25;
    // GET uses independently regenerated fixture data, not the caller's mutable object.
    final original = _data();
    // Restore the response object while preserving the caller Map identity.
    data['request'] = original['request'];
    await service.save(request, expectedResultFingerprint: expected);
    expect(bodies[0], bodies[1]);
    client.close();
  });
  test(
    'owner switch during save rejects response before private retrieval',
    () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final data = _data(), pending = Completer<http.Response>();
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return pending.future;
      });
      final service = Rebound25ArtifactService(
        client: client,
        session: session,
      );
      final future = service.save(
        data['request'] as Map<String, dynamic>,
        expectedResultFingerprint: _fingerprint(data),
      );
      _owner(session, 2);
      pending.complete(_response(data));
      await expectLater(future, throwsStateError);
      expect(calls, 1);
      client.close();
    },
  );
  test(
    'a saved result cannot be mislabeled as a different reviewed calculation',
    () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final data = _data();
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return _response(data);
      });
      final service = Rebound25ArtifactService(
        client: client,
        session: session,
      );
      await expectLater(
        service.save(
          data['request'] as Map<String, dynamic>,
          expectedResultFingerprint: 'f' * 64,
        ),
        throwsFormatException,
      );
      expect(calls, 1);
      client.close();
    },
  );
  for (final defect in [
    'license',
    'orders',
    'fixture',
    'time',
    'generated',
    'hash',
  ]) {
    test('private detail rejects incompatible artifact: $defect', () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      final data = _data(), hash = data['artifactHash'] as String;
      if (defect == 'license') data['licenseVerified'] = true;
      if (defect == 'orders') data['ordersEnabled'] = true;
      if (defect == 'fixture') data['fixtureId'] = 'real-provider';
      if (defect == 'time') data['createdAt'] = '2026-02-30T12:00:00Z';
      if (defect == 'generated') data['serverFixtureGenerated'] = false;
      if (defect == 'hash') data['artifactHash'] = 'a' * 64;
      final client = MockClient((_) async => _response(data));
      final service = Rebound25ArtifactService(
        client: client,
        session: session,
      );
      await expectLater(service.get(hash), throwsFormatException);
      client.close();
    });
  }
  test('owned index rejects duplicate identities', () async {
    final session = AuthSession.forTesting(_Store());
    _owner(session, 1);
    final data = _index(_data());
    (data['items'] as List).add((data['items'] as List).first);
    data['returnedCount'] = 2;
    final client = MockClient((_) async => _response(data));
    final service = Rebound25ArtifactService(client: client, session: session);
    await expectLater(service.list(), throwsFormatException);
    client.close();
  });
  for (final status in [401, 403, 404, 503]) {
    test('HTTP $status has no public fallback', () async {
      final session = AuthSession.forTesting(_Store());
      _owner(session, 1);
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', status);
      });
      final service = Rebound25ArtifactService(
        client: client,
        session: session,
      );
      await expectLater(
        service.get(_data()['artifactHash'] as String),
        throwsStateError,
      );
      expect(calls, 1);
      client.close();
    });
  }
}
