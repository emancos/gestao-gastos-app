import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import '../../../expenses/domain/expense.dart';
import '../../../expenses/presentation/expense_category_ui.dart';

/// Paleta harmônica por categoria (legível no tema claro e escuro).
Color colorForExpenseCategory(ExpenseCategory category, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return switch (category) {
    ExpenseCategory.food =>
      isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
    ExpenseCategory.transport =>
      isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
    ExpenseCategory.housing =>
      isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
    ExpenseCategory.bills =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
    ExpenseCategory.shopping =>
      isDark ? const Color(0xFFC084FC) : const Color(0xFF9333EA),
    ExpenseCategory.leisure =>
      isDark ? const Color(0xFFF472B6) : const Color(0xFFDB2777),
    ExpenseCategory.health =>
      isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
    ExpenseCategory.other =>
      isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
  };
}

/// Cor de um item do gráfico por categoria (suporta categorias personalizadas).
Color colorForCategoryTotal(CategoryTotal item, Brightness brightness) {
  if (item.isCustom) {
    return colorForCustomCategory(
      colorKey: item.customCategoryColorKey,
      fallbackSeed: item.customCategoryId!,
      brightness: brightness,
    );
  }
  return colorForExpenseCategory(item.category, brightness);
}

IconData iconForCategoryTotal(CategoryTotal item) {
  if (item.isCustom) {
    return iconForCustomCategory(item.customCategoryIconKey);
  }
  return item.category.icon;
}

/// Cores padronizadas para a composição do mês (Fixos, Individuais e Grupos).
class DashboardCompositionColors {
  DashboardCompositionColors._();

  static Color fixed(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF818CF8) : const Color(0xFF4338CA);

  static Color personal(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);

  static Color group(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF34D399) : const Color(0xFF059669);
}

const List<String> _ptBrMonthShort = [
  'Jan',
  'Fev',
  'Mar',
  'Abr',
  'Mai',
  'Jun',
  'Jul',
  'Ago',
  'Set',
  'Out',
  'Nov',
  'Dez',
];

String shortMonthLabel(int month) {
  if (month < 1 || month > 12) return '';
  return _ptBrMonthShort[month - 1];
}

/// Formata valores resumidos para o topo das barras (ex: 150000 -> "R$ 1,5k").
String _formatCompactCents(int cents) {
  if (cents == 0) return 'R\$ 0';
  final reais = cents / 100.0;
  if (reais >= 1000) {
    final k = reais / 1000.0;
    final formatted = k >= 10
        ? k.toStringAsFixed(0)
        : k.toStringAsFixed(1).replaceAll('.', ',');
    return 'R\$ ${formatted}k';
  }
  return 'R\$ ${reais.toStringAsFixed(0)}';
}

/// Barra horizontal proporcional de composição do mês: Fixos vs. Individual vs. Grupo.
class ExpenseCompositionBar extends StatelessWidget {
  const ExpenseCompositionBar({
    super.key,
    required this.fixedInCents,
    required this.personalInCents,
    required this.groupShareInCents,
  });

  final int fixedInCents;
  final int personalInCents;
  final int groupShareInCents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final total = fixedInCents + personalInCents + groupShareInCents;

    final fixedColor = DashboardCompositionColors.fixed(brightness);
    final personalColor = DashboardCompositionColors.personal(brightness);
    final groupColor = DashboardCompositionColors.group(brightness);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 12,
            child: total <= 0
                ? ColoredBox(color: theme.colorScheme.surfaceContainerHighest)
                : Row(
                    children: [
                      if (fixedInCents > 0)
                        Expanded(
                          flex: fixedInCents,
                          child: ColoredBox(color: fixedColor),
                        ),
                      if (personalInCents > 0)
                        Expanded(
                          flex: personalInCents,
                          child: ColoredBox(color: personalColor),
                        ),
                      if (groupShareInCents > 0)
                        Expanded(
                          flex: groupShareInCents,
                          child: ColoredBox(color: groupColor),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            _LegendDot(
              color: fixedColor,
              label: 'Fixos (${CurrencyUtils.formatCents(fixedInCents)})',
            ),
            _LegendDot(
              color: personalColor,
              label:
                  'Individual (${CurrencyUtils.formatCents(personalInCents)})',
            ),
            _LegendDot(
              color: groupColor,
              label: 'Grupos (${CurrencyUtils.formatCents(groupShareInCents)})',
            ),
          ],
        ),
      ],
    );
  }
}

/// Gráfico de rosca (Donut) de despesas do mês agrupadas por categoria.
class CategoryDonutChart extends StatelessWidget {
  const CategoryDonutChart({
    super.key,
    required this.categories,
    required this.totalInCents,
  });

  final List<CategoryTotal> categories;
  final int totalInCents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;

    if (categories.isEmpty || totalInCents <= 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            'Sem gastos registrados neste mês para exibir por categoria.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final slices = categories
        .map(
          (item) => _DonutSlice(
            percentage: item.percentage,
            color: colorForCategoryTotal(item, brightness),
          ),
        )
        .toList(growable: false);

    return Column(
      children: [
        SizedBox(
          height: 184,
          width: 184,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size.square(184),
                painter: _DonutChartPainter(
                  slices: slices,
                  strokeWidth: 24,
                  gapRadians: slices.length > 1 ? 0.035 : 0.0,
                  trackColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Total no mês',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        CurrencyUtils.formatCents(totalInCents),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ...categories.map((item) {
          final color = colorForCategoryTotal(item, brightness);
          final pctLabel = '${(item.percentage * 100).toStringAsFixed(1)}%';

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(iconForCategoryTotal(item), size: 16, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              item.label,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${CurrencyUtils.formatCents(item.amountInCents)} ($pctLabel)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: item.percentage.clamp(0.0, 1.0),
                          minHeight: 5,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _DonutSlice {
  const _DonutSlice({required this.percentage, required this.color});

  final double percentage;
  final Color color;
}

class _DonutChartPainter extends CustomPainter {
  const _DonutChartPainter({
    required this.slices,
    required this.strokeWidth,
    required this.gapRadians,
    required this.trackColor,
  });

  final List<_DonutSlice> slices;
  final double strokeWidth;
  final double gapRadians;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawCircle(center, radius, trackPaint);

    var startAngle = -math.pi / 2;
    const fullCircle = 2 * math.pi;

    for (final slice in slices) {
      if (slice.percentage <= 0) continue;

      final rawSweep = slice.percentage * fullCircle;
      final effectiveGap = rawSweep > gapRadians * 2 ? gapRadians : 0.0;
      final sweep = math.max(0.0, rawSweep - effectiveGap);

      final paint = Paint()
        ..color = slice.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        rect,
        startAngle + (effectiveGap / 2),
        sweep,
        false,
        paint,
      );

      startAngle += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    if (oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.gapRadians != gapRadians ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.slices.length != slices.length) {
      return true;
    }
    for (var i = 0; i < slices.length; i++) {
      if (oldDelegate.slices[i].percentage != slices[i].percentage ||
          oldDelegate.slices[i].color != slices[i].color) {
        return true;
      }
    }
    return false;
  }
}

/// Gráfico de barras empilhadas com projeção mensal (fixos + parcelas + compras).
/// Toque em qualquer coluna para saltar o Dashboard diretamente para aquele mês.
class MonthlyForecastBarChart extends StatelessWidget {
  const MonthlyForecastBarChart({
    super.key,
    required this.points,
    required this.selectedYear,
    required this.selectedMonth,
    this.monthlySalaryInCents,
    this.onSelectMonth,
  });

  final List<MonthlyForecastPoint> points;
  final int selectedYear;
  final int selectedMonth;
  final int? monthlySalaryInCents;
  final void Function(int year, int month)? onSelectMonth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final financialColors = theme.extension<FinancialColors>();

    if (points.isEmpty) {
      return const SizedBox.shrink();
    }

    final maxPointValue = points.fold<int>(
      0,
      (maxVal, p) => p.totalInCents > maxVal ? p.totalInCents : maxVal,
    );
    final salaryRef = monthlySalaryInCents ?? 0;
    final maxScale = math.max(maxPointValue, salaryRef);

    const double barAreaHeight = 148;
    final fixedColor = DashboardCompositionColors.fixed(brightness);
    final personalColor = DashboardCompositionColors.personal(brightness);
    final groupColor = DashboardCompositionColors.group(brightness);
    final salaryLineColor =
        (financialColors?.negative ?? theme.colorScheme.error).withValues(
          alpha: 0.75,
        );

    final double? salaryBottomOffset = (salaryRef > 0 && maxScale > 0)
        ? (salaryRef / maxScale).clamp(0.0, 1.0) * barAreaHeight
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: barAreaHeight + 62,
          child: Stack(
            children: [
              // Linha tracejada de referência do salário
              if (salaryBottomOffset != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 34 + salaryBottomOffset,
                  child: CustomPaint(
                    size: const Size(double.infinity, 2),
                    painter: _DashedLinePainter(color: salaryLineColor),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: points.map((point) {
                  final isSelected =
                      point.year == selectedYear &&
                      point.month == selectedMonth;
                  final total = point.totalInCents;
                  final double totalBarHeight = (maxScale > 0 && total > 0)
                      ? math.max(6.0, (total / maxScale) * barAreaHeight)
                      : 4.0;

                  // Segmentos proporcionais via flex: sempre cabem na barra,
                  // mesmo com a borda de seleção (que consome 2px por lado).
                  final int fixedFlex = point.fixedInCents > 0
                      ? point.fixedInCents
                      : 0;
                  final int personalFlex = point.personalInCents > 0
                      ? point.personalInCents
                      : 0;
                  final int groupFlex = total > 0
                      ? math.max(
                          0,
                          total - point.fixedInCents - point.personalInCents,
                        )
                      : 0;

                  final exceedsSalary =
                      salaryRef > 0 && point.totalInCents > salaryRef;

                  return Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: onSelectMonth == null
                          ? null
                          : () => onSelectMonth!(point.year, point.month),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            // Valor resumido acima da barra
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _formatCompactCents(total),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: exceedsSalary
                                      ? (financialColors?.negative ??
                                            theme.colorScheme.error)
                                      : isSelected
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            // Barra empilhada
                            Container(
                              width: 26,
                              height: totalBarHeight,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(7),
                                border: isSelected
                                    ? Border.all(
                                        color: theme.colorScheme.primary,
                                        width: 2,
                                      )
                                    : null,
                                color: total == 0
                                    ? theme.colorScheme.surfaceContainerHighest
                                    : null,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: total == 0
                                  ? null
                                  : Column(
                                      children: [
                                        if (groupFlex > 0)
                                          Expanded(
                                            flex: groupFlex,
                                            child: ColoredBox(
                                              color: groupColor,
                                              child: const SizedBox.expand(),
                                            ),
                                          ),
                                        if (personalFlex > 0)
                                          Expanded(
                                            flex: personalFlex,
                                            child: ColoredBox(
                                              color: personalColor,
                                              child: const SizedBox.expand(),
                                            ),
                                          ),
                                        if (fixedFlex > 0)
                                          Expanded(
                                            flex: fixedFlex,
                                            child: ColoredBox(
                                              color: fixedColor,
                                              child: const SizedBox.expand(),
                                            ),
                                          ),
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 8),
                            // Rótulo do mês (e indicador de ano se mudar)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: isSelected
                                  ? BoxDecoration(
                                      color: theme.colorScheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(8),
                                    )
                                  : null,
                              child: Text(
                                shortMonthLabel(point.month),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: isSelected
                                      ? theme.colorScheme.onPrimaryContainer
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            _LegendDot(color: fixedColor, label: 'Fixos'),
            _LegendDot(color: personalColor, label: 'Individual'),
            _LegendDot(color: groupColor, label: 'Grupos'),
            if (salaryRef > 0)
              _LegendDot(
                color: salaryLineColor,
                label: 'Salário (${CurrencyUtils.formatCents(salaryRef)})',
                isLine: true,
              ),
          ],
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
    this.isLine = false,
  });

  final Color color;
  final String label;
  final bool isLine;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: isLine ? 14 : 10,
          height: isLine ? 3 : 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(isLine ? 2 : 5),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;

    const dashWidth = 6.0;
    const dashSpace = 4.0;
    var startX = 0.0;
    final y = size.height / 2;

    while (startX < size.width) {
      final endX = math.min(startX + dashWidth, size.width);
      canvas.drawLine(Offset(startX, y), Offset(endX, y), paint);
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
