// Mandatory in the dedicated ephemeral full-stack CI step. No external service.
import 'dart:convert';

import 'package:app/features/analysis/presentation/widgets/rebound25_artifact_history_panel.dart';
import 'package:app/features/analysis/services/rebound25_artifact_review_service.dart';

import 'package:app/features/analysis/services/rebound25_artifact_service.dart';

import 'package:app/features/analysis/presentation/widgets/rebound25_research_panel.dart';
import 'package:app/features/analysis/services/rebound25_research_service.dart';

import 'package:app/features/analysis/presentation/widgets/persisted_market_research_form.dart';
import 'package:app/features/analysis/presentation/widgets/private_research_history_panel.dart';
import 'package:app/features/analysis/services/persisted_market_research_service.dart';
import 'package:app/features/analysis/services/private_research_history_service.dart';
import 'package:app/features/auth/models/auth_account.dart';
import 'package:app/features/auth/services/auth_session.dart';
import 'package:app/features/market/data/providers/athena_backend_market_data_provider.dart';
import 'package:app/features/market/models/market_quote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _base = String.fromEnvironment('ATHENA_SYNTHETIC_E2E_URL');

class _Creator extends PersistedMarketResearchService {
  _Creator(http.Client client) : super(baseUrl: _base, client: client);
  PersistedMarketResearchDraft? draft;
  @override
  Future<PrivateResearchCycleDetail> create(
    PersistedMarketResearchDraft value,
  ) {
    draft = value;
    return super.create(value);
  }
}

Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 200 && finder.evaluate().isEmpty; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  expect(finder, findsOneWidget);
}

void main() {
  testWidgets(
    'real FastAPI creation, idempotent retry, owner isolation and later UI recovery',
    (tester) async {
      final uri = Uri.parse(_base);
      expect(uri.scheme, 'http');
      expect(['127.0.0.1', 'localhost'], contains(uri.host));
      expect(uri.userInfo, isEmpty);
      final client = http.Client();
      addTearDown(client.close);
      addTearDown(() {
        AuthSession.instance.clear();
      });
      final suffix = DateTime.now().microsecondsSinceEpoch;
      Future<(AuthAccount, String)> register(String label) async {
        final email = 'synthetic-$label-$suffix@example.invalid';
        const password = 'Synthetic-CI-Only-Password-2026!';
        final response = await client.post(
          Uri.parse('$_base/api/v1/auth/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'password': password}),
        );
        expect(response.statusCode, 201);
        final account = AuthAccount.fromMap(
          (jsonDecode(response.body) as Map<String, dynamic>)['account']
              as Map<String, dynamic>,
        );
        final token = await client.post(
          Uri.parse('$_base/api/v1/auth/token'),
          body: {'username': email, 'password': password},
        );
        expect(token.statusCode, 200);
        return (
          account,
          (jsonDecode(token.body) as Map<String, dynamic>)['access_token']
              as String,
        );
      }

      final first = (await tester.runAsync(() => register('a')))!;
      final second = (await tester.runAsync(() => register('b')))!;
      expect(first.$1.id, 1);
      expect(second.$1.id, 2);
      AuthSession.instance.establish(accessToken: first.$2, account: first.$1);
      final cutoff = DateTime.now().toUtc();
      final provider = AthenaBackendMarketDataProvider(baseUrl: _base);
      addTearDown(provider.dispose);
      final history = (await tester.runAsync(
        () => provider.getPersistedHistoricalData(
          instrumentId: 1,
          symbol: 'SYNTH',
          sourceProvider: 'synthetic_fixture',
          observedFrom: cutoff.subtract(const Duration(days: 365)),
          observedTo: cutoff,
          asOf: cutoff,
        ),
      ))!;
      expect(history.containsSyntheticEvidence, true);
      expect(history.points, isNotEmpty);
      final creator = _Creator(client);
      final reader = PrivateResearchHistoryService(
        baseUrl: _base,
        client: client,
      );
      final sourceIndex = (await tester.runAsync(
        () => reader.load(symbol: 'SYNTH'),
      ))!;
      expect(sourceIndex.items.length, 2);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PersistedMarketResearchForm(
                quote: MarketQuote(
                  symbol: 'SYNTH',
                  instrumentId: 1,
                  companyName: 'Synthetic CI fixture',
                  canonicalIdentityStatus: 'matched_internal_listing',
                  currentPrice: 101,
                  change: 0,
                  changePercentage: 0,
                  currency: 'USD',
                  sourceProvider: 'synthetic_fixture',
                  updatedAt: cutoff,
                ),
                history: history,
                service: creator,
                historyService: reader,
              ),
            ),
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('market-cycle-thesis')),
        'Synthetic full-stack research question',
      );
      await tester.enterText(
        find.byKey(const Key('market-cycle-objection')),
        'Fixtures do not establish market performance',
      );
      await tester.ensureVisible(
        find.byKey(const Key('market-cycle-load-sources')),
      );
      await tester.tap(find.byKey(const Key('market-cycle-load-sources')));
      await tester.pump();
      for (final source in sourceIndex.items) {
        final option = find.byKey(
          ValueKey('market-cycle-use-source-${source.cycleHash}'),
        );
        await _until(tester, option);
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pump();
      }
      await tester.ensureVisible(find.byKey(const Key('market-cycle-review')));
      await tester.tap(find.byKey(const Key('market-cycle-review')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('market-cycle-submit')));
      await tester.tap(find.byKey(const Key('market-cycle-submit')));
      await tester.pump();
      await _until(tester, find.byKey(const Key('market-cycle-result')));
      final recovered = (await tester.runAsync(
        () => creator.create(creator.draft!),
      ))!;
      final index = (await tester.runAsync(
        () => reader.load(symbol: 'SYNTH'),
      ))!;
      expect(index.items.length, 3);
      expect(
        creator.draft!.sourceCycleHashes.toSet(),
        sourceIndex.items.map((entry) => entry.cycleHash).toSet(),
      );
      expect(
        index.items
            .where((entry) => entry.cycleHash == recovered.cycleHash)
            .length,
        1,
      );
      final denial = (await tester.runAsync(
        () => client.get(
          Uri.parse(
            '$_base/api/v1/recommendations/'
            'professional-research/research-cycle/private/${recovered.cycleHash}',
          ),
          headers: {'Authorization': 'Bearer ${second.$2}'},
        ),
      ))!;
      expect(denial.statusCode, 404);
      AuthSession.instance.establish(
        accessToken: second.$2,
        account: second.$1,
      );
      await tester.pump();
      expect(find.byKey(const Key('market-cycle-result')), findsNothing);
      expect(
        (await tester.runAsync(() => reader.load(symbol: 'SYNTH')))!.items,
        isEmpty,
      );
      AuthSession.instance.establish(accessToken: first.$2, account: first.$1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PrivateResearchHistoryPanel(
                symbol: 'SYNTH',
                service: reader,
              ),
            ),
          ),
        ),
      );
      await _until(tester, find.byKey(const Key('private-research-heading')));
      final openDestination = find.descendant(
        of: find.byKey(Key('private-research-${recovered.cycleHash}')),
        matching: find.text('Abrir investigación'),
      );
      await tester.ensureVisible(openDestination);
      await tester.tap(openDestination);
      await tester.pump();
      await _until(tester, find.byKey(const Key('private-research-detail')));
      expect(find.textContaining('Referencia news: SYNTHETIC'), findsOneWidget);
      expect(
        find.textContaining('Referencia investors: SYNTHETIC'),
        findsOneWidget,
      );
      for (final kind in ['News', 'ATHENA', 'Investors']) {
        await _until(
          tester,
          find.textContaining('Síntesis $kind no disponible:'),
        );
      }
      final strategyService = Rebound25ResearchService(
        baseUrl: _base,
        client: client,
      );
      final artifacts = Rebound25ArtifactService(
        baseUrl: _base,
        client: client,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Rebound25ResearchPanel(
                service: strategyService,
                artifactService: artifacts,
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const Key('rebound25-synthetic-warning')),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(const Key('rebound25-run')));
      await tester.tap(find.byKey(const Key('rebound25-run')));
      await tester.pump();
      await _until(tester, find.byKey(const Key('rebound25-result')));
      expect(find.textContaining('liquidación hipotética'), findsOneWidget);
      final save = find.byKey(const Key('rebound25-artifact-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pump();
      await _until(tester, find.byKey(const Key('rebound25-artifact-saved')));
      final stored = (await tester.runAsync(() => artifacts.list()))!;
      expect(stored.length, 1);
      final artifact = (await tester.runAsync(
        () => artifacts.get(stored.single.artifactHash),
      ))!;
      expect(artifact.result.instrumentId, 'SYNTHETIC-LAB-25');
      final forbiddenArtifact = (await tester.runAsync(
        () => client.get(
          Uri.parse(
            '$_base/api/v1/research/strategies/rebound25/artifacts/${artifact.artifactHash}',
          ),
          headers: {'Authorization': 'Bearer ${second.$2}'},
        ),
      ))!;
      expect(forbiddenArtifact.statusCode, 404);
      final reviews = Rebound25ArtifactReviewService(
        baseUrl: _base,
        client: client,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Rebound25ArtifactHistoryPanel(
                service: artifacts,
                reviewService: reviews,
              ),
            ),
          ),
        ),
      );
      final load = find.byKey(const Key('rebound25-artifact-history-load'));
      await tester.ensureVisible(load);
      await tester.tap(load);
      await tester.pump();
      final openArtifact = find.byKey(
        Key('rebound25-artifact-open-${artifact.artifactHash}'),
      );
      await _until(tester, openArtifact);
      await tester.ensureVisible(openArtifact);
      await tester.tap(openArtifact);
      await tester.pump();
      await _until(tester, find.byKey(const Key('rebound25-artifact-detail')));
      final riskLoad = find.byKey(const Key('rebound25-artifact-risk-load'));
      await tester.ensureVisible(riskLoad);
      await tester.tap(riskLoad);
      await tester.pump();
      await _until(
        tester,
        find.byKey(const Key('rebound25-artifact-risk-result')),
      );
      final foreignRisk = (await tester.runAsync(
        () => client.get(
          Uri.parse(
            '$_base/api/v1/research/strategies/rebound25/artifacts/${artifact.artifactHash}/closed-trade-risk',
          ),
          headers: {'Authorization': 'Bearer ${second.$2}'},
        ),
      ))!;
      expect(foreignRisk.statusCode, 404);
      final costLoad = find.byKey(const Key('rebound25-artifact-cost-load'));
      await tester.ensureVisible(costLoad);
      await tester.tap(costLoad);
      await tester.pump();
      await _until(
        tester,
        find.byKey(const Key('rebound25-artifact-cost-result')),
      );
      final foreignCosts = (await tester.runAsync(
        () => client.get(
          Uri.parse(
            '$_base/api/v1/research/strategies/rebound25/artifacts/${artifact.artifactHash}/cost-sensitivity',
          ),
          headers: {'Authorization': 'Bearer ${second.$2}'},
        ),
      ))!;
      expect(foreignCosts.statusCode, 404);
      expect(foreignCosts.headers['cache-control'], 'no-store');
      expect(foreignCosts.headers['pragma'], 'no-cache');
      await tester.enterText(
        find.byKey(const Key('rebound25-review-thesis')),
        'Human question about an artificial rebound calculation',
      );
      await tester.enterText(
        find.byKey(const Key('rebound25-review-objection')),
        'Artificial fixtures cannot demonstrate market profitability.',
      );
      final confirm = find.byKey(const Key('rebound25-review-confirm'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pump();
      final submit = find.byKey(const Key('rebound25-review-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      await _until(tester, find.byKey(const Key('rebound25-review-result')));
      final reviewedIndex = (await tester.runAsync(
        () => reader.load(symbol: 'SYNTH'),
      ))!;
      expect(reviewedIndex.items.length, 4);
      expect((await tester.runAsync(() => artifacts.list()))!.length, 1);
      // Populate a second page with explicit artificial parameter variants.
      // The original reviewed artifact must remain reachable after 20 new saves.
      final rawArtifact = (await tester.runAsync(
        () => client.get(
          Uri.parse(
            '$_base/api/v1/research/strategies/rebound25/artifacts/${artifact.artifactHash}',
          ),
          headers: {'Authorization': 'Bearer ${first.$2}'},
        ),
      ))!;
      expect(rawArtifact.statusCode, 200);
      final rawData = (jsonDecode(rawArtifact.body) as Map)['data'] as Map;
      final rawRequest = rawData['request'] as Map;
      late String comparisonHash;
      for (var variant = 3; variant <= 22; variant++) {
        final parameters = Map<String, dynamic>.from(
          rawRequest['parameters'] as Map,
        )..['takeProfitPct'] = variant.toDouble();
        if (variant == 22) {
          parameters['commissionBps'] = 2.0;
        }
        final savedVariant = (await tester.runAsync(
          () => client.post(
            Uri.parse('$_base/api/v1/research/strategies/rebound25/artifacts'),
            headers: {
              'Authorization': 'Bearer ${first.$2}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'fixtureId': rebound25ServerFixtureId,
              'parameters': parameters,
            }),
          ),
        ))!;
        expect(savedVariant.statusCode, 200);
        if (variant == 22) {
          comparisonHash =
              ((jsonDecode(savedVariant.body) as Map)['data']
                      as Map)['artifactHash']
                  as String;
        }
      }
      await tester.ensureVisible(load);
      await tester.tap(load);
      await tester.pump();
      final more = find.byKey(const Key('rebound25-artifact-history-more'));
      await _until(tester, more);
      expect(openArtifact, findsNothing);
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
      await _until(tester, openArtifact);
      await tester.ensureVisible(openArtifact);
      await tester.tap(openArtifact);
      await tester.pump();
      await _until(tester, find.byKey(const Key('rebound25-artifact-detail')));
      expect(
        find.textContaining(
          'Artefacto privado verificado: ${artifact.artifactHash}',
        ),
        findsOneWidget,
      );
      final selectComparison = find.byKey(
        const Key('rebound25-artifact-compare-select'),
      );
      await tester.ensureVisible(selectComparison);
      await tester.tap(selectComparison);
      await tester.pumpAndSettle();
      final choice = find
          .byKey(Key('rebound25-artifact-compare-choice-$comparisonHash'))
          .last;
      await _until(tester, choice);
      await tester.ensureVisible(choice);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      final compare = find.byKey(const Key('rebound25-artifact-compare-load'));
      await tester.ensureVisible(compare);
      await tester.tap(compare);
      await tester.pump();
      await _until(
        tester,
        find.byKey(const Key('rebound25-artifact-compare-result')),
      );
      expect(
        find.text('ADVERTENCIA: los supuestos de costes son diferentes.'),
        findsOneWidget,
      );
      final foreignComparison = (await tester.runAsync(
        () => client.get(
          Uri.parse(
            '$_base/api/v1/research/strategies/rebound25/artifacts/${artifact.artifactHash}/compare/$comparisonHash',
          ),
          headers: {'Authorization': 'Bearer ${second.$2}'},
        ),
      ))!;
      expect(foreignComparison.statusCode, 404);

      await tester.pumpWidget(const SizedBox.shrink());
      reviews.dispose();
      artifacts.dispose();
      strategyService.dispose();
      creator.dispose();
      reader.dispose();
    },
    skip: _base.isEmpty,
  );
}
