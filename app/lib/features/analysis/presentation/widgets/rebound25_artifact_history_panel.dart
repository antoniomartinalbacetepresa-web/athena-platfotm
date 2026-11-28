import 'package:flutter/material.dart';

import '../../../auth/services/auth_session.dart';
import '../../services/rebound25_artifact_service.dart';
import '../../services/rebound25_artifact_review_service.dart';
import 'rebound25_artifact_review_form.dart';

/// Separate research records; never adds positions, cash or events to Portfolio.
class Rebound25ArtifactHistoryPanel extends StatefulWidget {
  const Rebound25ArtifactHistoryPanel({
    super.key,
    this.service,
    this.reviewService,
  });
  final Rebound25ArtifactService? service;
  final Rebound25ArtifactReviewService? reviewService;
  @override
  State<Rebound25ArtifactHistoryPanel> createState() =>
      _Rebound25ArtifactHistoryPanelState();
}

class _Rebound25ArtifactHistoryPanelState
    extends State<Rebound25ArtifactHistoryPanel> {
  Rebound25ArtifactService? _owned;
  List<Rebound25ArtifactEntry>? _entries;
  Rebound25Artifact? _detail;
  String? _nextCursor;
  Rebound25ClosedTradeRisk? _risk;
  bool _riskLoading = false, _riskFailed = false;
  int _riskOperation = 0;
  void _clearRisk() {
    _riskOperation++;
    _risk = null;
    _riskLoading = _riskFailed = false;
  }

  Future<void> _loadRisk() async {
    final artifact = _detail;
    if (artifact == null ||
        _riskLoading ||
        !AuthSession.instance.isAuthenticated) {
      return;
    }
    final generation = _generation, operation = ++_riskOperation;
    setState(() {
      _riskLoading = true;
      _riskFailed = false;
      _risk = null;
    });
    try {
      final risk = await _service.loadClosedTradeRisk(artifact);
      if (!mounted ||
          generation != _generation ||
          operation != _riskOperation) {
        return;
      }
      setState(() {
        _risk = risk;
        _riskLoading = false;
      });
    } catch (_) {
      if (!mounted ||
          generation != _generation ||
          operation != _riskOperation) {
        return;
      }
      setState(() {
        _riskLoading = false;
        _riskFailed = true;
      });
    }
  }

  bool _loading = false;
  bool _failed = false;
  int _generation = 0;
  int _authority = AuthSession.instance.authorityVersion;
  Rebound25ArtifactService get _service =>
      widget.service ?? (_owned ??= Rebound25ArtifactService());
  @override
  void initState() {
    super.initState();
    AuthSession.instance.addListener(_sessionChanged);
  }

  void _clear() {
    ++_generation;
    _clearRisk();
    _entries = null;
    _nextCursor = null;
    _detail = null;
    _loading = false;
    _failed = false;
  }

  void _sessionChanged() {
    if (_authority == AuthSession.instance.authorityVersion) {
      return;
    }
    _authority = AuthSession.instance.authorityVersion;
    if (mounted) {
      setState(_clear);
    }
  }

  @override
  void didUpdateWidget(covariant Rebound25ArtifactHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _owned?.dispose();
      _owned = null;
      _clear();
    }
  }

  Future<void> _load([String? hash, bool more = false]) async {
    if (_loading || !AuthSession.instance.isAuthenticated) {
      return;
    }
    final generation = _generation;
    final cursor = more ? _nextCursor : null;
    if (more && cursor == null) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
      _detail = null;
      _clearRisk();
      if (hash == null && !more) {
        _entries = null;
        _nextCursor = null;
      }
    });
    try {
      if (hash == null) {
        final page = await _service.listPage(before: cursor);
        if (!mounted || generation != _generation) {
          return;
        }
        final existing = more
            ? (_entries ?? <Rebound25ArtifactEntry>[])
            : <Rebound25ArtifactEntry>[];
        final seen = existing.map((entry) => entry.artifactHash).toSet();
        if (page.items.any((entry) => !seen.add(entry.artifactHash)) ||
            page.nextCursor == cursor && cursor != null) {
          throw const FormatException('Página privada repetida.');
        }
        if (existing.isNotEmpty && page.items.isNotEmpty) {
          final previous = existing.last, first = page.items.first;
          if (first.createdAt.isAfter(previous.createdAt) ||
              (first.createdAt.isAtSameMomentAs(previous.createdAt) &&
                  first.artifactHash.compareTo(previous.artifactHash) <= 0)) {
            throw const FormatException('Orden de página privada inválido.');
          }
        }
        setState(() {
          _entries = [...existing, ...page.items];
          _nextCursor = page.nextCursor;
          _loading = false;
        });
      } else {
        final detail = await _service.get(hash);
        if (!mounted || generation != _generation) {
          return;
        }
        setState(() {
          _detail = detail;
          _loading = false;
        });
      }
    } catch (_) {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    ++_generation;
    AuthSession.instance.removeListener(_sessionChanged);
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Simulaciones guardadas — investigación privada',
        key: Key('rebound25-artifact-history-heading'),
      ),
      const Text(
        'DATOS ARTIFICIALES. Vista de lectura separada de tus posiciones, capital y saldo. '
        'Un backtest no acredita rentabilidad, datos reales ni órdenes ejecutadas.',
      ),
      if (!AuthSession.instance.isAuthenticated)
        const Text(
          'Inicia sesión para consultar tus simulaciones.',
          key: Key('rebound25-artifact-auth-required'),
        )
      else ...[
        TextButton(
          key: const Key('rebound25-artifact-history-load'),
          onPressed: _loading ? null : () => _load(),
          child: const Text('CARGAR MIS SIMULACIONES'),
        ),
        if (_loading)
          const LinearProgressIndicator(key: Key('rebound25-artifact-loading')),
        if (_failed)
          const Text(
            'No se pudo verificar la simulación privada. Reintenta la consulta.',
            key: Key('rebound25-artifact-error'),
          ),
        if (_entries != null && _entries!.isEmpty)
          const Text(
            'No hay simulaciones guardadas para esta cuenta.',
            key: Key('rebound25-artifact-empty'),
          ),
        if (_entries != null)
          const Text(
            'Simulaciones por fecha de guardado; hasta 20 por consulta.',
          ),
        if (_entries != null)
          for (final entry in _entries!)
            TextButton(
              key: ValueKey('rebound25-artifact-open-${entry.artifactHash}'),
              onPressed: _loading ? null : () => _load(entry.artifactHash),
              child: Text(
                'ABRIR ${entry.artifactHash.substring(0, 12)} · Guardado ${entry.createdAt.toIso8601String()}',
              ),
            ),
        if (_nextCursor != null)
          TextButton(
            key: const Key('rebound25-artifact-history-more'),
            onPressed: _loading ? null : () => _load(null, true),
            child: const Text('CARGAR MÁS SIMULACIONES'),
          ),
        if (_detail != null) ...[
          Text(
            'Artefacto privado verificado: ${_detail!.artifactHash}',
            key: const Key('rebound25-artifact-detail'),
          ),
          Text(
            'Disponible como investigación desde ${_detail!.createdAt.toIso8601String()}; '
            'no existía en el corte de la serie artificial de febrero de 2026.',
          ),
          Text(
            '${_detail!.result.tradeCount} operaciones simuladas cerradas · '
            'PnL simulado ${_detail!.result.totalNetPnl.toStringAsFixed(2)} ${_detail!.result.currency}',
          ),
          Text(
            'Benchmark de liquidación hipotética: ${_detail!.result.benchmarkHypotheticalPnl.toStringAsFixed(2)} '
            '${_detail!.result.currency}. Capital y exposición no normalizados.',
          ),
          SelectableText(
            'Huella del resultado: ${_detail!.result.resultFingerprint}',
          ),
          TextButton(
            key: const Key('rebound25-artifact-risk-load'),
            onPressed: _riskLoading ? null : _loadRisk,
            child: const Text('CALCULAR RIESGO ENTRE CIERRES SIMULADOS'),
          ),
          if (_riskLoading)
            const LinearProgressIndicator(
              key: Key('rebound25-artifact-risk-loading'),
            ),
          if (_riskFailed)
            const Text(
              'No se pudo verificar el riesgo de cierres. Reintenta la consulta.',
              key: Key('rebound25-artifact-risk-error'),
            ),
          if (_risk != null)
            Text(
              'Drawdown entre cierres simulados: ${_risk!.maxClosedTradeDrawdown.toStringAsFixed(2)} ${_risk!.currency}. '
              'Excluye posiciones abiertas y movimientos intradiarios. No es drawdown de cartera ni está normalizado por capital. '
              'Fuente disponible desde ${_risk!.availableAt.toIso8601String()}; '
              'informe recalculado ${_risk!.reportGeneratedAt.toIso8601String()}.',
              key: const Key('rebound25-artifact-risk-result'),
            ),
          Rebound25ArtifactReviewForm(
            key: ValueKey(_detail!.artifactHash),
            artifact: _detail!,
            service: widget.reviewService,
          ),
        ],
      ],
    ],
  );
}
