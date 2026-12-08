import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/models/peq_models.dart';
import '../../core/services/peq_dsp.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/theme/studio_widgets.dart';

class PeqCurveCard extends StatefulWidget {
  const PeqCurveCard({super.key, required this.profile, required this.metrics});

  final PeqProfile profile;
  final PeqResponseMetrics metrics;

  @override
  State<PeqCurveCard> createState() => _PeqCurveCardState();
}

class _PeqCurveCardState extends State<PeqCurveCard> {
  double? _hoverFrequencyHz;

  static const double _leftMargin = 38.0;
  static const double _rightMargin = 10.0;

  void _updateHover(Offset localPosition, double totalWidth) {
    final plotWidth = totalWidth - _leftMargin - _rightMargin;
    if (plotWidth <= 1.0) return;
    final dx = (localPosition.dx - _leftMargin).clamp(0.0, plotWidth);
    final t = dx / plotWidth;
    final logMin = math.log(PeqBand.minFrequencyHz);
    final logMax = math.log(PeqBand.maxFrequencyHz);
    final freq = math.exp(logMin + (logMax - logMin) * t);
    setState(() => _hoverFrequencyHz = freq);
  }

  String _formatFrequency(double hz) {
    if (hz >= 1000.0) {
      final khz = hz / 1000.0;
      return '${khz.toStringAsFixed(khz >= 10 ? 1 : 2)} kHz';
    }
    return '${hz.round()} Hz';
  }

  String _formatDb(double db) {
    final rounded = db.abs() < 0.05 ? 0.0 : db;
    final prefix = rounded > 0 ? '+' : '';
    return '$prefix${rounded.toStringAsFixed(1)} dB';
  }

  @override
  Widget build(BuildContext context) {
    final points = PeqDsp.evaluateCurve(widget.profile, pointCount: 240);
    final hoverFreq = _hoverFrequencyHz;
    final hoverCombinedDb = hoverFreq == null
        ? null
        : PeqDsp.evaluateEqGainAt(widget.profile.bands, hoverFreq) +
              widget.profile.preampDb;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const StudioSectionHeader(
              title: 'Kurva Respons Frekuensi',
              icon: Icons.show_chart,
            ),
            const SizedBox(height: 6),
            if (hoverFreq != null && hoverCombinedDb != null)
              Container(
                key: const Key('peq_curve_hover_readout'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: StudioColors.surfaceInset,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: StudioColors.borderInput),
                ),
                child: Text(
                  '${_formatFrequency(hoverFreq)} • ${_formatDb(hoverCombinedDb)}',
                  style: tabularTextStyle(
                    Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: hoverCombinedDb > 0.001
                          ? StudioColors.coralRed
                          : StudioColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              )
            else
              Text(
                'Ketuk grafik untuk baca Hz / dB',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return MouseRegion(
                  onHover: (event) => _updateHover(event.localPosition, width),
                  onExit: (_) => setState(() => _hoverFrequencyHz = null),
                  child: GestureDetector(
                    onTapDown: (details) =>
                        _updateHover(details.localPosition, width),
                    onPanUpdate: (details) =>
                        _updateHover(details.localPosition, width),
                    child: Container(
                      height: 210,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: StudioColors.spectrogramCanvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: StudioColors.border),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: CustomPaint(
                          painter: PeqCurvePainter(
                            profile: widget.profile,
                            points: points,
                            metrics: widget.metrics,
                            hoverFrequencyHz: hoverFreq,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                StudioMetricTile(
                  label: 'Puncak EQ',
                  value: _formatDb(widget.metrics.peakEqBoostDb),
                ),
                StudioMetricTile(
                  label: 'Puncak Total',
                  value: _formatDb(widget.metrics.peakCombinedDb),
                ),
                StudioMetricTile(
                  label: 'Saran Preamp',
                  value: _formatDb(widget.metrics.recommendedPreampDb),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PeqCurvePainter extends CustomPainter {
  PeqCurvePainter({
    required this.profile,
    required this.points,
    required this.metrics,
    this.hoverFrequencyHz,
  });

  final PeqProfile profile;
  final List<PeqCurvePoint> points;
  final PeqResponseMetrics metrics;
  final double? hoverFrequencyHz;

  static const double _leftPad = 38.0;
  static const double _rightPad = 10.0;
  static const double _topPad = 12.0;
  static const double _bottomPad = 24.0;

  static const List<(double hz, String label, bool major)> _freqGrid = [
    (20, '20', true),
    (50, '50', false),
    (100, '100', true),
    (200, '200', false),
    (500, '500', true),
    (1000, '1k', true),
    (2000, '2k', false),
    (5000, '5k', true),
    (10000, '10k', false),
    (20000, '20k', true),
  ];

  double _computeMaxDb() {
    final maxExcursion = [
      metrics.peakCombinedDb.abs(),
      metrics.minCombinedDb.abs(),
      metrics.peakEqBoostDb.abs(),
    ].reduce(math.max);
    if (maxExcursion > 18.0) return 24.0;
    if (maxExcursion > 12.0) return 18.0;
    return 12.0;
  }

  double _freqToX(double hz, Rect plot) {
    final logMin = math.log(PeqBand.minFrequencyHz);
    final logMax = math.log(PeqBand.maxFrequencyHz);
    final clamped = hz.clamp(PeqBand.minFrequencyHz, PeqBand.maxFrequencyHz);
    final t = (math.log(clamped) - logMin) / (logMax - logMin);
    return plot.left + t * plot.width;
  }

  double _dbToY(double db, double maxDb, Rect plot) {
    final clamped = db.clamp(-maxDb, maxDb);
    final t = (maxDb - clamped) / (2.0 * maxDb);
    return plot.top + t * plot.height;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      _leftPad,
      _topPad,
      math.max(_leftPad + 10, size.width - _rightPad),
      math.max(_topPad + 10, size.height - _bottomPad),
    );
    final maxDb = _computeMaxDb();
    final dbStep = maxDb <= 12.0 ? 6.0 : (maxDb <= 18.0 ? 6.0 : 12.0);
    final compactWidth = plot.width < 290.0;

    final gridPaint = Paint()
      ..color = StudioColors.borderSubtle
      ..strokeWidth = 1.0;

    final zeroPaint = Paint()
      ..color = StudioColors.borderInput
      ..strokeWidth = 1.2;

    const labelStyle = TextStyle(
      color: StudioColors.textSecondary,
      fontSize: 10,
      fontFeatures: [FontFeature.tabularFigures()],
    );

    // Horizontal dB gridlines and labels.
    for (var db = -maxDb; db <= maxDb + 0.01; db += dbStep) {
      final y = _dbToY(db, maxDb, plot);
      final isZero = db.abs() < 0.01;
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        isZero ? zeroPaint : gridPaint,
      );

      final text = isZero ? '0' : (db > 0 ? '+${db.round()}' : '${db.round()}');
      final tp = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(plot.left - tp.width - 6, y - tp.height / 2));
    }

    // Vertical log-frequency gridlines and labels.
    for (final (hz, label, major) in _freqGrid) {
      final x = _freqToX(hz, plot);
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), gridPaint);
      if (compactWidth && !major) continue;
      final tp = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final labelX = (x - tp.width / 2).clamp(plot.left, plot.right - tp.width);
      tp.paint(canvas, Offset(labelX, plot.bottom + 5));
    }

    if (points.isEmpty) return;

    final zeroY = _dbToY(0.0, maxDb, plot);

    // Clipping region fill (> 0 dB combined).
    final clippingPath = Path();
    var inClip = false;
    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      final x = _freqToX(pt.frequencyHz, plot);
      final y = _dbToY(pt.combinedGainDb, maxDb, plot);
      if (pt.combinedGainDb > 0.001) {
        if (!inClip) {
          clippingPath.moveTo(x, zeroY);
          clippingPath.lineTo(x, y);
          inClip = true;
        } else {
          clippingPath.lineTo(x, y);
        }
      } else if (inClip) {
        clippingPath.lineTo(x, zeroY);
        clippingPath.close();
        inClip = false;
      }
    }
    if (inClip) {
      clippingPath.lineTo(_freqToX(points.last.frequencyHz, plot), zeroY);
      clippingPath.close();
    }
    canvas.drawPath(
      clippingPath,
      Paint()
        ..color = StudioColors.coralRed.withValues(alpha: 0.22)
        ..style = PaintingStyle.fill,
    );

    // Subtle secondary EQ-only curve (without preamp) when preamp is active.
    if (profile.preampDb.abs() >= 0.05) {
      final rawEqPath = Path();
      for (var i = 0; i < points.length; i++) {
        final x = _freqToX(points[i].frequencyHz, plot);
        final y = _dbToY(points[i].eqGainDb, maxDb, plot);
        if (i == 0) {
          rawEqPath.moveTo(x, y);
        } else {
          rawEqPath.lineTo(x, y);
        }
      }
      canvas.drawPath(
        rawEqPath,
        Paint()
          ..color = StudioColors.textSecondary.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    // Combined PEQ magnitude response curve.
    final combinedPath = Path();
    for (var i = 0; i < points.length; i++) {
      final x = _freqToX(points[i].frequencyHz, plot);
      final y = _dbToY(points[i].combinedGainDb, maxDb, plot);
      if (i == 0) {
        combinedPath.moveTo(x, y);
      } else {
        combinedPath.lineTo(x, y);
      }
    }
    canvas.drawPath(
      combinedPath,
      Paint()
        ..color = StudioColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );

    // Active band center-frequency markers on the combined curve.
    final dotFill = Paint()..color = StudioColors.accent;
    final dotStroke = Paint()
      ..color = StudioColors.spectrogramCanvas
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (final band in profile.bands) {
      if (!band.isActive) continue;
      final eqDb = PeqDsp.evaluateEqGainAt(profile.bands, band.frequencyHz);
      final combinedDb = eqDb + profile.preampDb;
      final center = Offset(
        _freqToX(band.frequencyHz, plot),
        _dbToY(combinedDb, maxDb, plot),
      );
      canvas.drawCircle(center, 4.0, dotFill);
      canvas.drawCircle(center, 4.0, dotStroke);
    }

    // Interactive hover crosshair & cursor dot.
    if (hoverFrequencyHz != null) {
      final hx = _freqToX(hoverFrequencyHz!, plot);
      final eqDb = PeqDsp.evaluateEqGainAt(profile.bands, hoverFrequencyHz!);
      final combinedDb = eqDb + profile.preampDb;
      final hy = _dbToY(combinedDb, maxDb, plot);

      canvas.drawLine(
        Offset(hx, plot.top),
        Offset(hx, plot.bottom),
        Paint()
          ..color = StudioColors.textSecondary.withValues(alpha: 0.55)
          ..strokeWidth = 1.0,
      );
      canvas.drawCircle(
        Offset(hx, hy),
        5.0,
        Paint()
          ..color = combinedDb > 0.001
              ? StudioColors.coralRed
              : StudioColors.emerald,
      );
    }
  }

  @override
  bool shouldRepaint(covariant PeqCurvePainter oldDelegate) {
    return oldDelegate.profile != profile ||
        oldDelegate.metrics.peakCombinedDb != metrics.peakCombinedDb ||
        oldDelegate.metrics.minCombinedDb != metrics.minCombinedDb ||
        oldDelegate.hoverFrequencyHz != hoverFrequencyHz;
  }
}
