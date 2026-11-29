import 'package:flutter/material.dart';

/// Opções de aparência geral do aplicativo.
enum AppThemeStyle {
  system('system', 'Sistema'),
  day('day', 'Dia'),
  paper('paper', 'Papel'),
  dark('dark', 'Escuro');

  const AppThemeStyle(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static AppThemeStyle fromKey(String? key) {
    return switch (key?.trim()) {
      'day' => AppThemeStyle.day,
      'paper' || 'light' => AppThemeStyle.paper,
      'dark' => AppThemeStyle.dark,
      _ => AppThemeStyle.system,
    };
  }
}

/// Modos de visualização disponíveis para a biblioteca.
enum LibraryViewMode {
  grid('grid', 'Grade'),
  compactList('compactList', 'Resumida'),
  detailedList('detailedList', 'Completa');

  const LibraryViewMode(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static LibraryViewMode fromKey(String? key) {
    return LibraryViewMode.values.firstWhere(
      (mode) => mode.storageKey == key,
      orElse: () => LibraryViewMode.grid,
    );
  }
}

/// Temas de leitura aplicados ao leitor de PDF.
enum ReadingTheme {
  day(
    storageKey: 'day',
    label: 'Dia',
    viewerBackground: Color(0xFFF6F3EB),
    chromeBackground: Color(0xFFF6F3EB),
    chromeForeground: Color(0xFF1E1D1A),
    swatchColor: Color(0xFFFBF9F3),
  ),
  sepia(
    storageKey: 'sepia',
    label: 'Sépia',
    viewerBackground: Color(0xFFEADBC0),
    chromeBackground: Color(0xFFEDE1CA),
    chromeForeground: Color(0xFF3E3022),
    swatchColor: Color(0xFFF3E7CF),
  ),
  night(
    storageKey: 'night',
    label: 'Noite',
    viewerBackground: Color(0xFF1A1B1D),
    chromeBackground: Color(0xFF232427),
    chromeForeground: Color(0xFFD2D0CA),
    swatchColor: Color(0xFF28292D),
  ),
  console(
    storageKey: 'console',
    label: 'Console',
    viewerBackground: Color(0xFF0C120D),
    chromeBackground: Color(0xFF111A13),
    chromeForeground: Color(0xFFB7E1B9),
    swatchColor: Color(0xFF132216),
  );

  const ReadingTheme({
    required this.storageKey,
    required this.label,
    required this.viewerBackground,
    required this.chromeBackground,
    required this.chromeForeground,
    required this.swatchColor,
  });

  final String storageKey;
  final String label;
  final Color viewerBackground;
  final Color chromeBackground;
  final Color chromeForeground;
  final Color swatchColor;

  /// Fundo da página para modos de leitura fluida (EPUB e PDF Reflow).
  Color get readerPageBackground {
    switch (this) {
      case ReadingTheme.day:
        return const Color(0xFFFAF7F0);
      case ReadingTheme.sepia:
        return const Color(0xFFF2E6CF);
      case ReadingTheme.night:
        return const Color(0xFF1F2022);
      case ReadingTheme.console:
        return const Color(0xFF0E1510);
    }
  }

  /// Cor do texto principal para modos de leitura fluida (EPUB e PDF Reflow).
  Color get readerTextColor {
    switch (this) {
      case ReadingTheme.day:
        return const Color(0xFF1E1D1A);
      case ReadingTheme.sepia:
        return const Color(0xFF3E3022);
      case ReadingTheme.night:
        return const Color(0xFFCAC8C2);
      case ReadingTheme.console:
        return const Color(0xFFB2DFB4);
    }
  }

  /// Filtro de cor aplicado sobre as páginas do PDF para conforto visual.
  ColorFilter? get pageColorFilter {
    switch (this) {
      case ReadingTheme.day:
        return null;
      case ReadingTheme.sepia:
        return const ColorFilter.matrix(<double>[
          0.96, 0, 0, 0, 0,
          0, 0.91, 0, 0, 0,
          0, 0, 0.80, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case ReadingTheme.night:
        return const ColorFilter.matrix(<double>[
          -0.67, 0, 0, 0, 202,
          0, -0.66, 0, 0, 200,
          0, 0, -0.63, 0, 194,
          0, 0, 0, 1, 0,
        ]);
      case ReadingTheme.console:
        return const ColorFilter.matrix(<double>[
          -0.68, 0, 0, 0, 185,
          0, -0.81, 0, 0, 228,
          0, 0, -0.68, 0, 185,
          0, 0, 0, 1, 0,
        ]);
    }
  }

  static ReadingTheme fromKey(String? key) {
    return ReadingTheme.values.firstWhere(
      (theme) => theme.storageKey == key,
      orElse: () => ReadingTheme.day,
    );
  }
}

/// Tema global do PixelReader em sintonia com a identidade da logo
/// (azul-noite, ciano-petróleo e violeta suave sobre papel claro ou ardósia).
abstract final class AppTheme {
  static const Color _paperBg = Color(0xFFF1E7D2);
  static const Color _paperSurface = Color(0xFFE7DAC0);
  static const Color _paperCard = Color(0xFFF7F0E0);
  static const Color _paperText = Color(0xFF2B2118);
  static const Color _paperMuted = Color(0xFF6A5A48);
  static const Color _paperAccent = Color(0xFF0E6E85);
  static const Color _paperOutline = Color(0xFFD2C0A2);

  static const Color _dayBg = Color(0xFFFFFFFF);
  static const Color _daySurface = Color(0xFFF1F5F9);
  static const Color _dayCard = Color(0xFFF6F8FB);
  static const Color _dayText = Color(0xFF141923);
  static const Color _dayMuted = Color(0xFF5A6577);
  static const Color _dayAccent = Color(0xFF0E6E85);
  static const Color _dayOutline = Color(0xFFD8E0EA);

  static const Color _darkBg = Color(0xFF121722);
  static const Color _darkSurface = Color(0xFF182030);
  static const Color _darkCard = Color(0xFF1E283B);
  static const Color _darkText = Color(0xFFDCE4F0);
  static const Color _darkMuted = Color(0xFF8FA0B8);
  static const Color _darkAccent = Color(0xFF2DD4BF);
  static const Color _darkOutline = Color(0xFF2A364D);

  static ThemeData light() {
    final colorScheme = const ColorScheme.light(
      primary: _paperAccent,
      onPrimary: Colors.white,
      secondary: Color(0xFF6B4E9B),
      onSecondary: Colors.white,
      surface: _paperBg,
      onSurface: _paperText,
      surfaceContainerLowest: _paperCard,
      surfaceContainerLow: Color(0xFFECE0C8),
      surfaceContainer: _paperSurface,
      surfaceContainerHigh: Color(0xFFDFCFAF),
      outline: _paperOutline,
      outlineVariant: Color(0xFFDCCBB0),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: _paperBg,
      cardBg: _paperCard,
      mutedText: _paperMuted,
      dividerColor: _paperOutline,
    );
  }

  /// Tema diurno claro e nítido (branco puro, sem tom amarelado de papel).
  static ThemeData day() {
    final colorScheme = const ColorScheme.light(
      primary: _dayAccent,
      onPrimary: Colors.white,
      secondary: Color(0xFF6B4E9B),
      onSecondary: Colors.white,
      surface: _dayBg,
      onSurface: _dayText,
      surfaceContainerLowest: _dayBg,
      surfaceContainerLow: _daySurface,
      surfaceContainer: _dayCard,
      surfaceContainerHigh: Color(0xFFE6ECF3),
      outline: _dayOutline,
      outlineVariant: Color(0xFFE2E8F0),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: _dayBg,
      cardBg: _dayCard,
      mutedText: _dayMuted,
      dividerColor: _dayOutline,
    );
  }

  static ThemeData dark() {
    final colorScheme = const ColorScheme.dark(
      primary: _darkAccent,
      onPrimary: Color(0xFF061B22),
      secondary: Color(0xFFA78BFA),
      onSecondary: Color(0xFF170D2E),
      surface: _darkBg,
      onSurface: _darkText,
      surfaceContainerLowest: Color(0xFF0E131D),
      surfaceContainerLow: _darkSurface,
      surfaceContainer: _darkCard,
      surfaceContainerHigh: Color(0xFF253248),
      outline: _darkOutline,
      outlineVariant: Color(0xFF232E42),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: _darkBg,
      cardBg: _darkCard,
      mutedText: _darkMuted,
      dividerColor: _darkOutline,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required Color scaffoldBg,
    required Color cardBg,
    required Color mutedText,
    required Color dividerColor,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
    );

    return base.copyWith(
      chipTheme: base.chipTheme.copyWith(showCheckmark: false),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'serif',
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: dividerColor.withValues(alpha: 0.7)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardBg,
        indicatorColor: colorScheme.primary.withValues(alpha: 0.16),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.68),
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.72),
          );
        }),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        height: 68,
      ),
      dividerTheme: DividerThemeData(
        color: dividerColor.withValues(alpha: 0.7),
        thickness: 1,
      ),
      textTheme: base.textTheme.copyWith(
        headlineSmall: TextStyle(
          fontFamily: 'serif',
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
        titleLarge: TextStyle(
          fontFamily: 'serif',
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
        bodySmall: TextStyle(
          color: mutedText,
        ),
      ),
    );
  }
}
