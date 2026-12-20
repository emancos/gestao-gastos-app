import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Cores semânticas financeiras adaptadas para tema claro e escuro.
class FinancialColors extends ThemeExtension<FinancialColors> {
  const FinancialColors({
    required this.positive,
    required this.negative,
    required this.neutral,
  });

  final Color positive;
  final Color negative;
  final Color neutral;

  @override
  FinancialColors copyWith({Color? positive, Color? negative, Color? neutral}) {
    return FinancialColors(
      positive: positive ?? this.positive,
      negative: negative ?? this.negative,
      neutral: neutral ?? this.neutral,
    );
  }

  @override
  FinancialColors lerp(ThemeExtension<FinancialColors>? other, double t) {
    if (other is! FinancialColors) return this;
    return FinancialColors(
      positive: Color.lerp(positive, other.positive, t) ?? positive,
      negative: Color.lerp(negative, other.negative, t) ?? negative,
      neutral: Color.lerp(neutral, other.neutral, t) ?? neutral,
    );
  }
}

class AppTheme {
  // Azul principal do aplicativo
  static const Color _primaryBlueLight = Color(0xFF1D4ED8); // Blue 700
  static const Color _primaryBlueDark = Color(0xFF3B82F6); // Blue 500

  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _primaryBlueLight,
      primary: _primaryBlueLight,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFF3F6FC),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        elevation: 0,
        scrolledUnderElevation: 2,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      extensions: const [
        FinancialColors(
          positive: Color(0xFF15803D),
          negative: Color(0xFFB91C1C),
          neutral: Color(0xFF475569),
        ),
      ],
    );
  }

  static ThemeData get dark {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _primaryBlueDark,
      primary: const Color(0xFF60A5FA),
      brightness: Brightness.dark,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF0B1120), // Azul-marinho escuro
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 2,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: const Color(0xFF131F36),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF131F36),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      extensions: const [
        FinancialColors(
          positive: Color(0xFF4ADE80),
          negative: Color(0xFFF87171),
          neutral: Color(0xFF94A3B8),
        ),
      ],
    );
  }
}

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void setThemeMode(ThemeMode mode) {
    state = mode;
  }

  void cycleThemeMode() {
    switch (state) {
      case ThemeMode.system:
        state = ThemeMode.dark;
      case ThemeMode.dark:
        state = ThemeMode.light;
      case ThemeMode.light:
        state = ThemeMode.system;
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
