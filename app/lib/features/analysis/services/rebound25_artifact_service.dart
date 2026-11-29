import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../auth/services/auth_session.dart';
import 'rebound25_research_service.dart';

const rebound25ServerFixtureId = 'synthetic-rebound25-demo-v1';
final _artifactHashPattern = RegExp(r'^[a-f0-9]{64}$');

class Rebound25ArtifactEntry {
  const Rebound25ArtifactEntry({
    required this.artifactHash,
    required this.createdAt,
  });
  final String artifactHash;
  final DateTime createdAt;
}

/// Owner-scoped keyset page; cursor is the final returned artifact identity.
class Rebound25ArtifactPage {
  Rebound25ArtifactPage({
    required List<Rebound25ArtifactEntry> items,
    this.nextCursor,
  }) : items = List.unmodifiable(items);
  final List<Rebound25ArtifactEntry> items;
  final String? nextCursor;
}

/// Stored artificial calculation; createdAt is availability, not simulated asOf.
class Rebound25Artifact extends Rebound25ArtifactEntry {
  const Rebound25Artifact({
    required super.artifactHash,
    required super.createdAt,
    required this.result,
    this.parameters = const {},
    this.seriesAsOf,
  });
  final Rebound25ResearchResult result;
  final Map<String, dynamic> parameters;
  final DateTime? seriesAsOf;
}

/// Monetary drawdown between closed artificial trades, not portfolio equity risk.
class Rebound25ClosedTradeRisk {
  const Rebound25ClosedTradeRisk({
    required this.closedTradeCount,
    required this.winCount,
    required this.lossCount,
    required this.flatCount,
    required this.grossProfit,
    required this.grossLoss,
    required this.totalNetPnl,
    required this.maxClosedTradeDrawdown,
    required this.profitFactor,
    required this.winRate,
    required this.availableAt,
    required this.seriesAsOf,
    required this.reportGeneratedAt,
    required this.currency,
  });
  final int closedTradeCount, winCount, lossCount, flatCount;
  final double grossProfit, grossLoss, totalNetPnl, maxClosedTradeDrawdown;
  final double? profitFactor, winRate;
  final DateTime availableAt, seriesAsOf, reportGeneratedAt;
  final String currency;
}

class Rebound25ClosedTradeComparison {
  Rebound25ClosedTradeComparison({
    required this.left,
    required this.right,
    required this.deltaNetPnl,
    required this.deltaMaxClosedTradeDrawdown,
    required List<String> changedParameters,
    required this.sameCostAssumptions,
    required this.samePositionUnits,
    required this.reportGeneratedAt,
    Map<String, dynamic> leftParameters = const {},
    Map<String, dynamic> rightParameters = const {},
  }) : changedParameters = List.unmodifiable(changedParameters),
       leftParameters = Map.unmodifiable(leftParameters),
       rightParameters = Map.unmodifiable(rightParameters);
  final Rebound25ClosedTradeRisk left, right;
  final double deltaNetPnl, deltaMaxClosedTradeDrawdown;
  final List<String> changedParameters;
  final Map<String, dynamic> leftParameters, rightParameters;
  final bool sameCostAssumptions, samePositionUnits;
  final DateTime reportGeneratedAt;
}

class Rebound25CostScenario {
  Rebound25CostScenario({
    required this.multiplier,
    required this.calculated,
    this.closedTradeCount,
    this.totalNetPnl,
    this.maxClosedTradeDrawdown,
    this.deltaNetPnlFromBaseline,
    Map<String, double> costAssumptions = const {},
  }) : costAssumptions = Map.unmodifiable(costAssumptions);
  final int multiplier;
  final bool calculated;
  final int? closedTradeCount;
  final double? totalNetPnl, maxClosedTradeDrawdown, deltaNetPnlFromBaseline;
  final Map<String, double> costAssumptions;
}

class Rebound25CostSensitivity {
  Rebound25CostSensitivity({
    required List<Rebound25CostScenario> scenarios,
    required this.availableAt,
    required this.seriesAsOf,
    required this.reportGeneratedAt,
    required this.currency,
  }) : scenarios = List.unmodifiable(scenarios);
  final List<Rebound25CostScenario> scenarios;
  final DateTime availableAt, seriesAsOf, reportGeneratedAt;
  final String currency;
}

class Rebound25ArtifactService {
  Rebound25ArtifactService({
    String baseUrl = const String.fromEnvironment(
      'ATHENA_BACKEND_URL',
      defaultValue: 'http://127.0.0.1:8000',
    ),
    http.Client? client,
    AuthSession? session,
    this.timeout = const Duration(seconds: 15),
  }) : _baseUrl = _origin(baseUrl),
       _client = client ?? http.Client(),
       _ownsClient = client == null,
       _session = session ?? AuthSession.instance {
    if (timeout <= Duration.zero) {
      throw ArgumentError('Timeout inválido.');
    }
  }

  final String _baseUrl;
  final http.Client _client;
  final bool _ownsClient;
  final AuthSession _session;
  final Duration timeout;
  static const maxResponseBytes = 512 * 1024;
  final _snapshots = Expando<String>();
  final _pending = <String, Future<Rebound25Artifact>>{};
  bool _disposed = false;

  static String _origin(String text) {
    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                const {'127.0.0.1', 'localhost', '::1'}.contains(uri.host)))) {
      throw ArgumentError('Origen de backend no válido.');
    }
    return text.replaceAll(RegExp(r'/+$'), '');
  }

  void _authority(String token, int version) {
    if (_disposed ||
        !_session.isAuthenticated ||
        _session.accessToken != token ||
        _session.authorityVersion != version) {
      throw StateError('La sesión cambió durante la consulta de simulaciones.');
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String suffix, {
    String? body,
  }) async {
    final token = _session.accessToken;
    final version = _session.authorityVersion;
    if (_disposed ||
        !_session.isAuthenticated ||
        token == null ||
        token.trim().isEmpty) {
      throw StateError('Inicia sesión para consultar simulaciones privadas.');
    }
    Future<Map<String, dynamic>> operation() async {
      final request =
          http.Request(
              method,
              Uri.parse(
                '$_baseUrl/api/v1/research/strategies/rebound25/artifacts$suffix',
              ),
            )
            ..followRedirects = false
            ..headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = body;
      }
      final response = await _client.send(request);
      _authority(token, version);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        _authority(token, version);
        if (bytes.length + chunk.length > maxResponseBytes) {
          throw const FormatException(
            'Respuesta de simulación demasiado grande.',
          );
        }
        bytes.add(chunk);
      }
      _authority(token, version);
      if (response.statusCode != 200) {
        throw StateError('Simulación privada no disponible para esta cuenta.');
      }
      final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (decoded is! Map<String, dynamic> ||
          decoded['data'] is! Map<String, dynamic>) {
        throw const FormatException('Respuesta privada inválida.');
      }
      final data = decoded['data'] as Map<String, dynamic>;
      _flags(data);
      return data;
    }

    final data = await operation().timeout(timeout);
    _authority(token, version);
    return data;
  }

  static void _flags(Map<String, dynamic> data) {
    if (data['ownerBindingVerified'] != true ||
        data['evidenceKind'] != 'synthetic_fixture' ||
        data['automaticTrading'] != false ||
        data['ordersEnabled'] != false ||
        data['productionEligible'] != false ||
        data['licenseVerified'] != false ||
        data['outOfSampleValidated'] != false) {
      throw const FormatException(
        'El artefacto perdió sus límites sintéticos.',
      );
    }
  }

  static Rebound25ArtifactEntry _entry(Map<String, dynamic> data) {
    final hash = data['artifactHash'];
    final createdText = data['createdAt'];
    final explicit =
        createdText is String &&
        RegExp(
          r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,6})?(?:Z|\+00:00)$',
        ).hasMatch(createdText);
    final created = data['createdAt'] is String
        ? DateTime.tryParse(data['createdAt'] as String)
        : null;
    if (data['fixtureId'] != rebound25ServerFixtureId ||
        hash is! String ||
        !_artifactHashPattern.hasMatch(hash) ||
        created == null ||
        !created.isUtc ||
        !explicit ||
        created.isAfter(DateTime.now().toUtc()) ||
        created.toIso8601String().substring(0, 19) !=
            createdText.substring(0, 19)) {
      throw const FormatException('Identidad de simulación inválida.');
    }
    return Rebound25ArtifactEntry(artifactHash: hash, createdAt: created);
  }

  static Rebound25Artifact _detail(Map<String, dynamic> data) {
    final entry = _entry(data);
    final request = data['request'];
    final rawResult = data['result'];
    if (data['serverFixtureGenerated'] != true ||
        request is! Map<String, dynamic> ||
        rawResult is! Map<String, dynamic> ||
        request['instrumentId'] != 'SYNTHETIC-LAB-25' ||
        request['currency'] != 'USD' ||
        request['bars'] is! List ||
        (request['bars'] as List).length != 40) {
      throw const FormatException(
        'La simulación no procede de la plantilla del servidor.',
      );
    }
    final result = Rebound25ResearchResult.fromJson(
      rawResult,
      request: request,
    );
    if (entry.createdAt.isBefore(DateTime.parse(rawResult['asOf'] as String))) {
      throw const FormatException('Disponibilidad del artefacto incoherente.');
    }
    return Rebound25Artifact(
      artifactHash: entry.artifactHash,
      createdAt: entry.createdAt,
      result: result,
      seriesAsOf: DateTime.parse(rawResult['asOf'] as String),
      parameters: Map<String, dynamic>.unmodifiable(
        rawResult['parameters'] as Map<String, dynamic>,
      ),
    );
  }

  Future<Rebound25Artifact> save(
    Map<String, dynamic> researchRequest, {
    required String expectedResultFingerprint,
  }) {
    if (!_session.isAuthenticated || _disposed) {
      return Future.error(StateError('Se requiere autenticación.'));
    }
    if (!_artifactHashPattern.hasMatch(expectedResultFingerprint)) {
      return Future.error(
        const FormatException('Huella del resultado inválida.'),
      );
    }
    final String body;
    try {
      body = _snapshots[researchRequest] ??= jsonEncode({
        'fixtureId': rebound25ServerFixtureId,
        'parameters': researchRequest['parameters'],
      });
      if (utf8.encode(body).length > 16 * 1024) {
        throw const FormatException();
      }
    } catch (_) {
      return Future.error(
        const FormatException('Parámetros de guardado inválidos.'),
      );
    }
    final version = _session.authorityVersion;
    final key = '$version:$expectedResultFingerprint:$body';
    final existing = _pending[key];
    if (existing != null) {
      return existing;
    }
    final future = _save(body, expectedResultFingerprint, version);
    _pending[key] = future;
    future.then(
      (_) {
        _pending.remove(key);
      },
      onError: (Object _, StackTrace _) {
        _pending.remove(key);
      },
    );
    return future;
  }

  Future<Rebound25Artifact> _save(
    String body,
    String expected,
    int version,
  ) async {
    final artifact = _detail(await _send('POST', '', body: body));
    if (artifact.result.resultFingerprint != expected ||
        _session.authorityVersion != version) {
      throw const FormatException(
        'El cálculo guardado no coincide con el resultado revisado.',
      );
    }
    final recovered = await get(artifact.artifactHash);
    if (recovered.result.resultFingerprint != expected ||
        recovered.createdAt != artifact.createdAt ||
        _session.authorityVersion != version) {
      throw const FormatException(
        'No se pudo verificar la recuperación privada.',
      );
    }
    return recovered;
  }

  Future<Rebound25Artifact> get(String hash) async {
    if (!_artifactHashPattern.hasMatch(hash)) {
      throw const FormatException('Hash de artefacto inválido.');
    }
    final artifact = _detail(await _send('GET', '/$hash'));
    if (artifact.artifactHash != hash) {
      throw const FormatException('Artefacto privado incompatible.');
    }
    return artifact;
  }

  Future<Rebound25ClosedTradeRisk> loadClosedTradeRisk(
    Rebound25Artifact artifact,
  ) async {
    if (!_artifactHashPattern.hasMatch(artifact.artifactHash) ||
        !artifact.createdAt.isUtc ||
        artifact.createdAt.isAfter(DateTime.now().toUtc())) {
      throw const FormatException('Artefacto de riesgo inválido.');
    }
    final data = await _send(
      'GET',
      '/${artifact.artifactHash}/closed-trade-risk',
    );
    return _parseRisk(data, artifact);
  }

  Rebound25ClosedTradeRisk _parseRisk(
    Map<String, dynamic> data,
    Rebound25Artifact artifact,
  ) {
    _flags(data);
    const failure = FormatException(
      'Riesgo de cierres sintéticos no verificable.',
    );
    DateTime instant(Object? value) {
      if (value is! String ||
          !RegExp(
            r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|\+00:00)$',
          ).hasMatch(value)) {
        throw failure;
      }
      final parsed = DateTime.tryParse(value);
      if (parsed == null ||
          !parsed.isUtc ||
          parsed.isAfter(DateTime.now().toUtc()) ||
          parsed.toIso8601String().substring(0, 19) != value.substring(0, 19)) {
        throw failure;
      }
      return parsed;
    }

    int count(Object? value) {
      if (value is! int || value < 0 || value > 5000) {
        throw failure;
      }
      return value;
    }

    double number(Object? value, {bool signed = false}) {
      if (value is! num || !value.isFinite || (!signed && value < 0)) {
        throw failure;
      }
      return value.toDouble();
    }

    bool same(double a, double b) => _sameRiskNumber(a, b);
    final available = instant(data['availableAt']),
        series = instant(data['seriesAsOf']),
        generated = instant(data['reportGeneratedAt']);
    final total = count(data['closedTradeCount']),
        wins = count(data['winCount']),
        losses = count(data['lossCount']),
        flats = count(data['flatCount']);
    final profit = number(data['grossProfit']),
        loss = number(data['grossLoss']),
        net = number(data['totalNetPnl'], signed: true),
        drawdown = number(data['maxClosedTradeDrawdown']);
    final factor = data['profitFactor'] == null
        ? null
        : number(data['profitFactor']);
    final rate = data['winRate'] == null ? null : number(data['winRate']);
    if (data['schema'] != 'athena.synthetic-closed-trade-risk.v1' ||
        data['artifactHash'] != artifact.artifactHash ||
        data['resultFingerprint'] != artifact.result.resultFingerprint ||
        data['instrumentId'] != artifact.result.instrumentId ||
        data['currency'] != artifact.result.currency ||
        data['basis'] != 'closed_trade_net_pnl_excludes_open_positions' ||
        data['grossAmountsBasis'] !=
            'positive_and_absolute_negative_net_pnl_after_costs' ||
        data['availabilityBasis'] !=
            'artifact_created_at_not_report_generation' ||
        generated.isBefore(available) ||
        data['capitalNormalized'] != false ||
        data['fullEquityDrawdownAvailable'] != false ||
        !available.isAtSameMomentAs(artifact.createdAt) ||
        series.isAfter(available) ||
        total != artifact.result.tradeCount ||
        total != wins + losses + flats ||
        !same(net, artifact.result.totalNetPnl) ||
        !same(net, profit - loss) ||
        (wins == 0 ? profit != 0 : profit <= 0) ||
        (losses == 0 ? loss != 0 : loss <= 0) ||
        drawdown > loss + 1e-8 ||
        (loss == 0
            ? factor != null
            : factor == null || !same(factor, profit / loss)) ||
        (total == 0
            ? rate != null
            : rate == null || !same(rate, wins / total))) {
      throw failure;
    }
    return Rebound25ClosedTradeRisk(
      closedTradeCount: total,
      winCount: wins,
      lossCount: losses,
      flatCount: flats,
      grossProfit: profit,
      grossLoss: loss,
      totalNetPnl: net,
      maxClosedTradeDrawdown: drawdown,
      profitFactor: factor,
      winRate: rate,
      availableAt: available,
      seriesAsOf: series,
      reportGeneratedAt: generated,
      currency: artifact.result.currency,
    );
  }

  static bool _sameRiskNumber(double a, double b) {
    if (!a.isFinite || !b.isFinite) {
      return false;
    }
    var scale = 1.0;
    if (a.abs() > scale) {
      scale = a.abs();
    }
    if (b.abs() > scale) {
      scale = b.abs();
    }
    return (a / scale - b / scale).abs() <= 1e-8;
  }

  Future<Rebound25ClosedTradeComparison> compareClosedTradeRisk(
    Rebound25Artifact left,
    Rebound25Artifact right,
  ) async {
    const failure = FormatException('Comparación sintética no verificable.');
    if (!_artifactHashPattern.hasMatch(left.artifactHash) ||
        !_artifactHashPattern.hasMatch(right.artifactHash) ||
        left.artifactHash == right.artifactHash ||
        !left.createdAt.isUtc ||
        !right.createdAt.isUtc ||
        left.createdAt.isAfter(DateTime.now().toUtc()) ||
        right.createdAt.isAfter(DateTime.now().toUtc()) ||
        left.result.instrumentId != right.result.instrumentId ||
        left.result.currency != right.result.currency) {
      throw failure;
    }
    final data = await _send(
      'GET',
      '/${left.artifactHash}/compare/${right.artifactHash}',
    );
    final leftData = data['left'],
        rightData = data['right'],
        changed = data['changedParameters'];
    if (leftData is! Map<String, dynamic> ||
        rightData is! Map<String, dynamic> ||
        changed is! List) {
      throw failure;
    }
    final leftRisk = _parseRisk(leftData, left),
        rightRisk = _parseRisk(rightData, right);
    const allowed = {
      'commission_bps',
      'lookback_sessions',
      'max_confirmation_sessions',
      'max_holding_sessions',
      'max_volume_participation',
      'min_average_volume',
      'min_rebound_pct',
      'min_relative_volume',
      'order_units',
      'slippage_bps',
      'spread_bps',
      'stop_loss_pct',
      'take_profit_pct',
      'version',
    };
    for (final protocol in [left.parameters, right.parameters]) {
      if (protocol.length != allowed.length ||
          !allowed.containsAll(protocol.keys)) {
        throw failure;
      }
    }
    final expectedChanges =
        allowed
            .where((key) => left.parameters[key] != right.parameters[key])
            .toList()
          ..sort();
    final parameters = <String>[];
    for (final value in changed) {
      if (value is! String ||
          !allowed.contains(value) ||
          (parameters.isNotEmpty && parameters.last.compareTo(value) >= 0)) {
        throw failure;
      }
      parameters.add(value);
    }
    double number(Object? value) {
      if (value is! num || !value.isFinite) {
        throw failure;
      }
      return value.toDouble();
    }

    bool same(double a, double b) => _sameRiskNumber(a, b);
    final delta = number(data['deltaNetPnl']),
        drawdown = number(data['deltaMaxClosedTradeDrawdown']);
    final stamp = data['reportGeneratedAt'];
    final generated = stamp is String ? DateTime.tryParse(stamp) : null;
    final sameCosts = !parameters.any(
      const {'commission_bps', 'spread_bps', 'slippage_bps'}.contains,
    );
    final sameUnits = !parameters.contains('order_units');
    if (data['schema'] != 'athena.synthetic-closed-trade-comparison.v1' ||
        data['basis'] != 'same_server_fixture_closed_net_pnl_not_alpha' ||
        data['capitalAndExposureComparable'] != false ||
        !leftRisk.seriesAsOf.isAtSameMomentAs(rightRisk.seriesAsOf) ||
        !data.containsKey('strategyWinner') ||
        data['strategyWinner'] != null ||
        parameters.length != expectedChanges.length ||
        !List.generate(
          parameters.length,
          (index) => parameters[index] == expectedChanges[index],
        ).every((same) => same) ||
        data['sameCostAssumptions'] != sameCosts ||
        data['samePositionUnits'] != sameUnits ||
        (parameters.isEmpty !=
            (left.result.parametersFingerprint ==
                right.result.parametersFingerprint)) ||
        !same(delta, rightRisk.totalNetPnl - leftRisk.totalNetPnl) ||
        !same(
          drawdown,
          rightRisk.maxClosedTradeDrawdown - leftRisk.maxClosedTradeDrawdown,
        ) ||
        stamp is! String ||
        !RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|\+00:00)$',
        ).hasMatch(stamp) ||
        generated == null ||
        !generated.isUtc ||
        generated.isAfter(DateTime.now().toUtc()) ||
        generated.toIso8601String().substring(0, 19) !=
            stamp.substring(0, 19) ||
        generated.isBefore(leftRisk.reportGeneratedAt) ||
        generated.isBefore(rightRisk.reportGeneratedAt)) {
      throw failure;
    }
    return Rebound25ClosedTradeComparison(
      left: leftRisk,
      right: rightRisk,
      deltaNetPnl: delta,
      deltaMaxClosedTradeDrawdown: drawdown,
      changedParameters: parameters,
      leftParameters: left.parameters,
      rightParameters: right.parameters,
      sameCostAssumptions: sameCosts,
      samePositionUnits: sameUnits,
      reportGeneratedAt: generated,
    );
  }

  Future<Rebound25CostSensitivity> loadCostSensitivity(
    Rebound25Artifact artifact,
  ) async {
    const failure = FormatException(
      'Sensibilidad de costes sintéticos no verificable.',
    );
    if (!_artifactHashPattern.hasMatch(artifact.artifactHash) ||
        !artifact.createdAt.isUtc ||
        artifact.createdAt.isAfter(DateTime.now().toUtc()) ||
        artifact.seriesAsOf == null ||
        !artifact.seriesAsOf!.isUtc ||
        artifact.seriesAsOf!.isAfter(artifact.createdAt)) {
      throw failure;
    }
    const costKeys = {'commission_bps', 'spread_bps', 'slippage_bps'};
    final baselineCosts = <String, double>{};
    for (final key in costKeys) {
      final value = artifact.parameters[key];
      if (value is! num || !value.isFinite || value < 0) {
        throw failure;
      }
      baselineCosts[key] = value.toDouble();
    }
    final zeroCosts = baselineCosts.values.every((cost) => cost == 0);
    final data = await _send(
      'GET',
      '/${artifact.artifactHash}/cost-sensitivity',
    );
    DateTime instant(Object? value) {
      if (value is! String ||
          !RegExp(
            r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|\+00:00)$',
          ).hasMatch(value)) {
        throw failure;
      }
      final parsed = DateTime.tryParse(value);
      if (parsed == null ||
          !parsed.isUtc ||
          parsed.isAfter(DateTime.now().toUtc()) ||
          parsed.toIso8601String().substring(0, 19) != value.substring(0, 19)) {
        throw failure;
      }
      return parsed;
    }

    double number(Object? value, {bool signed = false}) {
      if (value is! num || !value.isFinite || (!signed && value < 0)) {
        throw failure;
      }
      return value.toDouble();
    }

    final available = instant(data['availableAt']),
        series = instant(data['seriesAsOf']),
        generated = instant(data['reportGeneratedAt']);
    final rows = data['scenarios'];
    if (data['schema'] != 'athena.synthetic-rebound25-cost-sensitivity.v1' ||
        data['artifactHash'] != artifact.artifactHash ||
        data['resultFingerprint'] != artifact.result.resultFingerprint ||
        data['fixtureId'] != rebound25ServerFixtureId ||
        data['stressDefinition'] !=
            'multiply_commission_full_spread_slippage_only' ||
        data['availabilityBasis'] !=
            'input_artifact_created_at_not_stress_report' ||
        data['stressPrecommitted'] != false ||
        data['readOnly'] != true ||
        data['capitalNormalized'] != false ||
        data['fullEquityDrawdownAvailable'] != false ||
        !data.containsKey('strategyWinner') ||
        data['strategyWinner'] != null ||
        !available.isAtSameMomentAs(artifact.createdAt) ||
        generated.isBefore(available) ||
        !series.isAtSameMomentAs(artifact.seriesAsOf!) ||
        series.isAfter(available) ||
        rows is! List ||
        rows.length != 3) {
      throw failure;
    }
    final scenarios = <Rebound25CostScenario>[];
    for (var index = 0; index < 3; index++) {
      final row = rows[index], multiplier = const [1, 2, 4][index];
      if (row is! Map<String, dynamic> ||
          row['multiplier'] is! int ||
          row['multiplier'] != multiplier) {
        throw failure;
      }
      if (row['status'] == 'unavailable') {
        if (index == 0 ||
            zeroCosts ||
            row.length != 3 ||
            row['reason'] != 'invalid_stressed_cost_assumptions') {
          throw failure;
        }
        scenarios.add(
          Rebound25CostScenario(multiplier: multiplier, calculated: false),
        );
        continue;
      }
      final assumptions = row['costAssumptions'],
          count = row['closedTradeCount'],
          fingerprint = row['resultFingerprint'];
      if (row['status'] != 'calculated' ||
          assumptions is! Map<String, dynamic> ||
          assumptions.length != 3 ||
          !costKeys.containsAll(assumptions.keys) ||
          count is! int ||
          count < 0 ||
          count > 5000 ||
          fingerprint is! String ||
          !_artifactHashPattern.hasMatch(fingerprint)) {
        throw failure;
      }
      final costs = <String, double>{};
      for (final key in costKeys) {
        final value = number(assumptions[key]),
            expected = baselineCosts[key]! * multiplier;
        if (!_sameRiskNumber(value, expected)) {
          throw failure;
        }
        costs[key] = value;
      }
      final net = number(row['totalNetPnl'], signed: true),
          drawdown = number(row['maxClosedTradeDrawdown']),
          delta = number(row['deltaNetPnlFromBaseline'], signed: true);
      if (!_sameRiskNumber(delta, net - artifact.result.totalNetPnl) ||
          ((index == 0 || zeroCosts) &&
              (fingerprint != artifact.result.resultFingerprint ||
                  count != artifact.result.tradeCount ||
                  !_sameRiskNumber(net, artifact.result.totalNetPnl) ||
                  delta != 0))) {
        throw failure;
      }
      scenarios.add(
        Rebound25CostScenario(
          multiplier: multiplier,
          calculated: true,
          costAssumptions: costs,
          closedTradeCount: count,
          totalNetPnl: net,
          maxClosedTradeDrawdown: drawdown,
          deltaNetPnlFromBaseline: delta,
        ),
      );
    }
    return Rebound25CostSensitivity(
      scenarios: scenarios,
      availableAt: available,
      seriesAsOf: series,
      reportGeneratedAt: generated,
      currency: artifact.result.currency,
    );
  }

  Future<List<Rebound25ArtifactEntry>> list() async => (await listPage()).items;

  Future<Rebound25ArtifactPage> listPage({String? before}) async {
    if (before != null && !_artifactHashPattern.hasMatch(before)) {
      throw const FormatException('Cursor de simulaciones inválido.');
    }
    final data = await _send(
      'GET',
      '?limit=20${before == null ? '' : '&before=$before'}',
    );
    final rows = data['items'];
    final next = data['nextCursor'];
    if (data['metadataOnly'] != true ||
        data['readOnly'] != true ||
        rows is! List ||
        rows.length > 20 ||
        data['limit'] != 20 ||
        data['returnedCount'] is! int ||
        data['returnedCount'] != rows.length ||
        !data.containsKey('nextCursor') ||
        data['hasMore'] is! bool ||
        (next != null &&
            (next is! String || !_artifactHashPattern.hasMatch(next))) ||
        data['hasMore'] != (next != null)) {
      throw const FormatException('Índice de simulaciones inválido.');
    }
    final seen = <String>{};
    final items = <Rebound25ArtifactEntry>[];
    for (final value in rows) {
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Entrada privada inválida.');
      }
      final entry = _entry(value);
      if (!seen.add(entry.artifactHash) || entry.artifactHash == before) {
        throw const FormatException('Artefacto o cursor repetido.');
      }
      if (items.isNotEmpty) {
        final previous = items.last;
        if (entry.createdAt.isAfter(previous.createdAt) ||
            (entry.createdAt.isAtSameMomentAs(previous.createdAt) &&
                entry.artifactHash.compareTo(previous.artifactHash) <= 0)) {
          throw const FormatException('Orden de simulaciones inválido.');
        }
      }
      items.add(entry);
    }
    if (next != null &&
        (items.isEmpty || next != items.last.artifactHash || next == before)) {
      throw const FormatException('Cursor privado no vinculado.');
    }
    return Rebound25ArtifactPage(items: items, nextCursor: next);
  }

  void dispose() {
    _disposed = true;
    if (_ownsClient) {
      _client.close();
    }
  }
}
