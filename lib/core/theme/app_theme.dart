import 'package:flutter/material.dart';

/// Gelir/gider/uyarı renkleri; açık ve koyu temada ayrı tonlar.
@immutable
class FinanceColors extends ThemeExtension<FinanceColors> {
  const FinanceColors({required this.income, required this.expense, required this.warning, required this.estimate});

  final Color income;
  final Color expense;
  final Color warning;
  final Color estimate;

  static const light = FinanceColors(
    income: Color(0xFF17723F),
    expense: Color(0xFFB42318),
    warning: Color(0xFFB54708),
    estimate: Color(0xFF6B6F80),
  );
  static const dark = FinanceColors(
    income: Color(0xFF6FD49A),
    expense: Color(0xFFFF8A80),
    warning: Color(0xFFFFB86B),
    estimate: Color(0xFFA4A8B8),
  );

  @override
  FinanceColors copyWith({Color? income, Color? expense, Color? warning, Color? estimate}) => FinanceColors(
    income: income ?? this.income,
    expense: expense ?? this.expense,
    warning: warning ?? this.warning,
    estimate: estimate ?? this.estimate,
  );

  @override
  FinanceColors lerp(FinanceColors? other, double t) {
    if (other == null) return this;
    return FinanceColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      estimate: Color.lerp(estimate, other.estimate, t)!,
    );
  }
}

extension FinanceColorsX on BuildContext {
  FinanceColors get fin => Theme.of(this).extension<FinanceColors>() ?? FinanceColors.light;
}

const _seed = Color(0xFF1F4E79);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: brightness);
  return base.copyWith(
    extensions: [brightness == Brightness.light ? FinanceColors.light : FinanceColors.dark],
    scaffoldBackgroundColor: brightness == Brightness.light ? const Color(0xFFF5F6F8) : scheme.surface,
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    appBarTheme: AppBarTheme(
      backgroundColor: brightness == Brightness.light ? const Color(0xFFF5F6F8) : scheme.surface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    dataTableTheme: DataTableThemeData(
      headingTextStyle: base.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant),
      dataRowMinHeight: 40,
      dataRowMaxHeight: 52,
      headingRowHeight: 40,
    ),
  );
}

/// Tabular rakamlar: tutar sütunları hizalı dursun.
const tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
