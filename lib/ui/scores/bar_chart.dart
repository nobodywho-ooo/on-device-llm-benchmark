import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:llm_bench/ui/scores/model_colors.dart';

class BarDatum {
  final String label;
  final double value; // on the chart's 0–[max] scale
  final String valueText;
  final String tooltip;

  /// Bar colour per theme, e.g. the model's logo colour; null for the default.
  final Color? Function(bool dark)? color;

  /// SVG asset shown before the label on a white rounded tile, or null.
  final String? logo;
  const BarDatum(
    this.label,
    this.value,
    this.valueText,
    this.tooltip, {
    this.color,
    this.logo,
  });
}

/// Vertical bar chart, one series: value written inside the top of each bar,
/// labels slanted under the axis, dotted recessive gridlines, hover tooltip.
class ScoreBarChart extends StatelessWidget {
  const ScoreBarChart({
    super.key,
    required this.data,
    this.max = 100,
    this.ticks = const [0, 25, 50, 75, 100],
    this.height = 320,
  });

  final List<BarDatum> data;
  final double max;
  final List<double> ticks;
  final double height;

  // Default bar colour (reference palette, categorical slot 1, blue), stepped
  // per mode. A datum's own colour wins.
  static const _barLight = Color(0xFF257DE0);
  static const _barDark = Color(0xFF338CED);
  static const _labelArea = 150.0;
  static const _labelWidth = 190.0;
  static const _axisWidth =
      64.0; // tick labels + room for the first slanted label

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final bar = dark ? _barDark : _barLight;
    final muted = theme.colorScheme.mutedForeground;
    final small = theme.textTheme.small.copyWith(
      fontSize: 12,
      color: theme.colorScheme.foreground,
    );
    final plotHeight = height - _labelArea;

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // y-axis tick labels
          SizedBox(
            width: _axisWidth,
            height: plotHeight,
            child: Stack(
              children: [
                for (final t in ticks)
                  Positioned(
                    right: 6,
                    top: (plotHeight * (1 - t / max) - 8).clamp(
                      0,
                      plotHeight - 16,
                    ),
                    child: Text(
                      t == t.roundToDouble()
                          ? t.toStringAsFixed(0)
                          : t.toStringAsFixed(1),
                      style: small.copyWith(color: muted, fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: [
                SizedBox(
                  height: plotHeight,
                  child: CustomPaint(
                    painter: _GridPainter(
                      ticks: ticks,
                      max: max,
                      color: theme.colorScheme.border,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final d in data)
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Tooltip(
                                message: d.tooltip,
                                waitDuration: Duration.zero,
                                child: () {
                                  final fill = d.color?.call(dark) ?? bar;
                                  return Container(
                                    width: 64,
                                    height: (plotHeight * (d.value / max))
                                        .clamp(2, plotHeight),
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ), // 2px gap between bars
                                    decoration: BoxDecoration(
                                      color: fill,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(4),
                                      ),
                                    ),
                                    alignment: Alignment.topCenter,
                                    padding: const EdgeInsets.only(top: 8),
                                    child: plotHeight * (d.value / max) >= 28
                                        ? Text(
                                            d.valueText,
                                            style: small.copyWith(
                                              color: onColor(fill),
                                              fontWeight: FontWeight.w700,
                                            ),
                                          )
                                        : null,
                                  );
                                }(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // Labels slant down-left from under each bar's centre. A value
                // too big for a short bar is appended to its label instead.
                SizedBox(
                  height: _labelArea,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final d in data)
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, c) => Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned(
                                  right: c.maxWidth / 2,
                                  top: 8,
                                  child: Transform.rotate(
                                    angle: -0.785, // 45°
                                    alignment: Alignment.topRight,
                                    child: SizedBox(
                                      width: _labelWidth,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          if (d.logo != null) ...[
                                            _Logo(d.logo!),
                                            const SizedBox(width: 6),
                                          ],
                                          Flexible(
                                            child: Text(
                                              plotHeight * (d.value / max) >= 28
                                                  ? d.label
                                                  : '${d.label} · ${d.valueText}',
                                              style: small,
                                              maxLines: 2,
                                              textAlign: TextAlign.right,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A model logo on a white rounded tile, readable in both themes.
class _Logo extends StatelessWidget {
  const _Logo(this.asset);
  final String asset;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: const Color(0x1F000000)),
    ),
    child: SvgPicture.asset(
      asset,
      fit: BoxFit.contain,
      theme: const SvgTheme(currentColor: Color(0xFF111111)),
    ),
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter({required this.ticks, required this.max, required this.color});
  final List<double> ticks;
  final double max;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (final t in ticks) {
      final y = (size.height * (1 - t / max)).clamp(0.5, size.height - 0.5);
      if (t == 0) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        continue;
      }
      for (var x = 0.0; x < size.width; x += 6) {
        canvas.drawLine(Offset(x, y), Offset(x + 2, y), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.color != color || old.max != max || old.ticks != ticks;
}
