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
    parameters: Map<String, dynamic>.unmodifiable(
      (data['result'] as Map)['parameters'] as Map<String, dynamic>,
    ),
    result: Rebound25ResearchResult.fromJson(
      data['result'] as Map<String, dynamic>,
      request: data['request'] as Map<String, dynamic>,
    ),
  );
}

void main() {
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
