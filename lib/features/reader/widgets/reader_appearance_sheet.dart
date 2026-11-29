import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../controllers/settings_controller.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/reader_typography.dart';

/// Painel de aparência inspirado no Kindle (Fonte, Espaçamento, Margens, Alinhamento e Cor da página).
class ReaderAppearanceSheet extends StatelessWidget {
  const ReaderAppearanceSheet({
    super.key,
    required this.settingsController,
  });

  final SettingsController settingsController;

  static Future<void> show(
    BuildContext context, {
    required SettingsController settingsController,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ReaderAppearanceSheet(
        settingsController: settingsController,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: settingsController,
      builder: (context, _) {
        final typography = settingsController.typography;
        final readingTheme = settingsController.readingTheme;

        return DefaultTabController(
          length: 2,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outline.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const TabBar(
                    tabs: <Tab>[
                      Tab(text: 'Fonte'),
                      Tab(text: 'Layout'),
                    ],
                  ),
                  SizedBox(
                    height: math.min(
                      350.0,
                      MediaQuery.sizeOf(context).height * 0.65,
                    ),
                    child: TabBarView(
                      children: <Widget>[
                        _FontTab(
                          typography: typography,
                          onChanged: settingsController.updateTypography,
                          onReset: settingsController.resetTypography,
                        ),
                        _LayoutTab(
                          typography: typography,
                          readingTheme: readingTheme,
                          onTypographyChanged: settingsController.updateTypography,
                          onThemeChanged: settingsController.setReadingTheme,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FontTab extends StatelessWidget {
  const _FontTab({
    required this.typography,
    required this.onChanged,
    required this.onReset,
  });

  final ReaderTypographySettings typography;
  final ValueChanged<ReaderTypographySettings> onChanged;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ReaderFontFamily.values.map((font) {
              final selected = typography.fontFamily == font;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onChanged(typography.copyWith(fontFamily: font)),
                  child: Container(
                    width: 82,
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: selected
                          ? colorScheme.primary.withValues(alpha: 0.14)
                          : colorScheme.surfaceContainerLow,
                      border: Border.all(
                        color: selected
                            ? colorScheme.primary
                            : colorScheme.outline.withValues(alpha: 0.4),
                        width: selected ? 1.8 : 1,
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Text(
                          'Aa',
                          style: TextStyle(
                            fontFamily: font.cssFamily,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: selected
                                ? colorScheme.primary
                                : colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          font.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: selected
                                ? colorScheme.primary
                                : colorScheme.onSurface.withValues(alpha: 0.8),
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: <Widget>[
            const Text('A', style: TextStyle(fontSize: 13)),
            Expanded(
              child: Slider(
                value: typography.fontSize,
                min: 14,
                max: 28,
                divisions: 14,
                label: '${typography.fontSize.round()}',
                onChanged: (value) =>
                    onChanged(typography.copyWith(fontSize: value)),
              ),
            ),
            const Text('A', style: TextStyle(fontSize: 22)),
          ],
        ),
        const SizedBox(height: 6),
        _SliderRow(
          label: 'Espaçamento entre linhas',
          valueLabel: typography.lineHeight.toStringAsFixed(1),
          value: typography.lineHeight,
          min: 1.2,
          max: 2.2,
          divisions: 10,
          onChanged: (value) =>
              onChanged(typography.copyWith(lineHeight: value)),
        ),
        _SliderRow(
          label: 'Espaçamento entre parágrafos',
          valueLabel: '${typography.paragraphSpacing.round()} px',
          value: typography.paragraphSpacing,
          min: 6,
          max: 28,
          divisions: 11,
          onChanged: (value) =>
              onChanged(typography.copyWith(paragraphSpacing: value)),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: onReset,
            child: const Text('Redefinir padrões'),
          ),
        ),
      ],
    );
  }
}

class _LayoutTab extends StatelessWidget {
  const _LayoutTab({
    required this.typography,
    required this.readingTheme,
    required this.onTypographyChanged,
    required this.onThemeChanged,
  });

  final ReaderTypographySettings typography;
  final ReadingTheme readingTheme;
  final ValueChanged<ReaderTypographySettings> onTypographyChanged;
  final ValueChanged<ReadingTheme> onThemeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      children: <Widget>[
        Text(
          'Cor da página',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: ReadingTheme.values.map((option) {
            final selected = option == readingTheme;
            return Padding(
              padding: const EdgeInsets.only(right: 14),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => onThemeChanged(option),
                child: Column(
                  children: <Widget>[
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: option.swatchColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected
                              ? colorScheme.primary
                              : colorScheme.outline,
                          width: selected ? 2.6 : 1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      option.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(growable: false),
        ),
        const SizedBox(height: 18),
        Text(
          'Margens',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<double>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<double>>[
            ButtonSegment<double>(value: 14, label: Text('Estreita')),
            ButtonSegment<double>(value: 24, label: Text('Média')),
            ButtonSegment<double>(value: 38, label: Text('Larga')),
          ],
          selected: <double>{_closestMarginOption(typography.horizontalPadding)},
          onSelectionChanged: (selection) => onTypographyChanged(
            typography.copyWith(horizontalPadding: selection.first),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Alinhamento',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<bool>>[
            ButtonSegment<bool>(
              value: true,
              icon: Icon(Icons.format_align_justify_rounded, size: 18),
              label: Text('Justificado'),
            ),
            ButtonSegment<bool>(
              value: false,
              icon: Icon(Icons.format_align_left_rounded, size: 18),
              label: Text('À esquerda'),
            ),
          ],
          selected: <bool>{typography.justified},
          onSelectionChanged: (selection) => onTypographyChanged(
            typography.copyWith(justified: selection.first),
          ),
        ),
        const SizedBox(height: 14),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Animação de página'),
          subtitle: const Text('Efeito de folha virando ao passar de página'),
          value: typography.pageTurnAnimation,
          onChanged: (value) => onTypographyChanged(
            typography.copyWith(pageTurnAnimation: value),
          ),
        ),
      ],
    );
  }

  double _closestMarginOption(double current) {
    if (current <= 18) return 14;
    if (current >= 32) return 38;
    return 24;
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(label, style: theme.textTheme.bodySmall),
            Text(
              valueLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
