import 'package:flutter/material.dart';

import '../../../controllers/settings_controller.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_theme.dart';

/// Barra compacta de controle da leitura por voz no rodapé do leitor.
class ReaderTtsBar extends StatelessWidget {
  const ReaderTtsBar({
    super.key,
    required this.state,
    required this.readingTheme,
    required this.settingsController,
    this.includeBottomSafeArea = true,
  });

  final TtsPlaybackState state;
  final ReadingTheme readingTheme;
  final SettingsController settingsController;
  final bool includeBottomSafeArea;

  @override
  Widget build(BuildContext context) {
    final fg = readingTheme.chromeForeground;
    final bg = readingTheme.chromeBackground;
    final accent = Theme.of(context).colorScheme.primary;
    final speedLabel = '${state.rate.toStringAsFixed(state.rate % 1 == 0 ? 1 : 2)}x';
    final locationLabel = state.pageNumber > 0
        ? '${state.unitLabel} ${state.pageNumber}'
        : state.unitLabel;
    final statusText = state.status == TtsStatus.error
        ? (state.errorMessage ?? 'Erro ao reproduzir voz')
        : state.status == TtsStatus.loading
            ? 'Preparando voz...'
            : state.currentText.isNotEmpty
                ? state.currentText
                : 'Leitura por voz';

    return SafeArea(
      top: false,
      bottom: includeBottomSafeArea,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Material(
          color: bg.withValues(alpha: 0.96),
          elevation: 6,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: fg.withValues(alpha: 0.14)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.graphic_eq_rounded,
                            size: 13,
                            color: fg,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            locationLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: fg,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: fg.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => ReaderTtsSettingsSheet.show(
                        context,
                        settingsController: settingsController,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: fg.withValues(alpha: 0.25)),
                        ),
                        child: Text(
                          speedLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: fg,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'Encerrar leitura por voz',
                      onPressed: () => TtsService.instance.stop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: fg.withValues(alpha: 0.78),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: fg,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => ReaderTtsSettingsSheet.show(
                        context,
                        settingsController: settingsController,
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 17),
                      label: const Text(
                        'Voz',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        IconButton(
                          tooltip: 'Trecho anterior',
                          onPressed: state.chunkIndex > 0
                              ? () => TtsService.instance.previous()
                              : null,
                          icon: Icon(
                            Icons.skip_previous_rounded,
                            color: state.chunkIndex > 0
                                ? fg
                                : fg.withValues(alpha: 0.35),
                          ),
                        ),
                        IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor:
                                Theme.of(context).colorScheme.onPrimary,
                          ),
                          tooltip: state.isPlaying ? 'Pausar' : 'Continuar',
                          onPressed: () => TtsService.instance.togglePlayPause(),
                          icon: state.status == TtsStatus.loading
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimary,
                                  ),
                                )
                              : Icon(
                                  state.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                        ),
                        IconButton(
                          tooltip: 'Próximo trecho',
                          onPressed: state.chunkIndex + 1 < state.totalChunks
                              ? () => TtsService.instance.next()
                              : null,
                          icon: Icon(
                            Icons.skip_next_rounded,
                            color: state.chunkIndex + 1 < state.totalChunks
                                ? fg
                                : fg.withValues(alpha: 0.35),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(
                      width: 64,
                      child: Text(
                        state.totalChunks > 0
                            ? '${state.chunkIndex + 1}/${state.totalChunks}'
                            : '',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 11,
                          color: fg.withValues(alpha: 0.68),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Painel modal para configurar velocidade, tom e voz offline do dispositivo.
class ReaderTtsSettingsSheet extends StatefulWidget {
  const ReaderTtsSettingsSheet({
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
      showDragHandle: true,
      builder: (_) =>
          ReaderTtsSettingsSheet(settingsController: settingsController),
    );
  }

  @override
  State<ReaderTtsSettingsSheet> createState() => _ReaderTtsSettingsSheetState();
}

class _ReaderTtsSettingsSheetState extends State<ReaderTtsSettingsSheet> {
  static const List<double> _speedPresets = <double>[
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
  ];

  List<TtsVoiceInfo>? _voices;
  bool _loadingVoices = true;

  @override
  void initState() {
    super.initState();
    _loadVoices();
  }

  Future<void> _loadVoices() async {
    final voices = await TtsService.instance.getVoices();
    if (!mounted) return;
    setState(() {
      _voices = voices;
      _loadingVoices = false;
    });
  }

  Future<void> _setRate(double value) async {
    await widget.settingsController.setTtsRate(value);
    await TtsService.instance.setRate(value);
  }

  Future<void> _setPitch(double value) async {
    await widget.settingsController.setTtsPitch(value);
    await TtsService.instance.setPitch(value);
  }

  Future<void> _setVoice(String? voiceName) async {
    await widget.settingsController.setTtsVoiceName(voiceName);
    await TtsService.instance.setVoice(voiceName);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.settingsController,
      builder: (context, _) {
        final rate = widget.settingsController.ttsRate;
        final pitch = widget.settingsController.ttsPitch;
        final selectedVoice = widget.settingsController.ttsVoiceName;
        final theme = Theme.of(context);

        return SafeArea(
          top: false,
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.65,
            minChildSize: 0.45,
            maxChildSize: 0.88,
            builder: (context, scrollController) {
              return ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: <Widget>[
                  Text(
                    'Configurações de Voz',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: 'serif',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Usa gratuitamente as vozes offline já instaladas no seu Android (sem custos ou limite de uso). Você pode baixar vozes em Português (BR) de maior qualidade nas configurações de Síntese de Voz do aparelho.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        'Velocidade',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        '${rate.toStringAsFixed(2)}x',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: rate,
                    min: 0.5,
                    max: 2.0,
                    divisions: 30,
                    label: '${rate.toStringAsFixed(2)}x',
                    onChanged: (value) => _setRate(value),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _speedPresets.map((preset) {
                      final isSelected = (rate - preset).abs() < 0.03;
                      return ChoiceChip(
                        label: Text('${preset}x'),
                        selected: isSelected,
                        onSelected: (_) => _setRate(preset),
                      );
                    }).toList(growable: false),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        'Tom da voz',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        pitch.toStringAsFixed(2),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: pitch,
                    min: 0.7,
                    max: 1.4,
                    divisions: 14,
                    label: pitch.toStringAsFixed(2),
                    onChanged: (value) => _setPitch(value),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Voz instalada',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  if (_loadingVoices)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if ((_voices ?? const <TtsVoiceInfo>[]).isEmpty)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.record_voice_over_outlined),
                      title: const Text('Voz padrão do sistema (pt-BR)'),
                      subtitle: const Text(
                        'Nenhuma voz adicional listada pelo sistema.',
                      ),
                      trailing: selectedVoice == null
                          ? Icon(
                              Icons.check_circle_rounded,
                              color: theme.colorScheme.primary,
                            )
                          : null,
                      onTap: () => _setVoice(null),
                    )
                  else ...<Widget>[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.auto_awesome_outlined),
                      title: const Text('Padrão automático (pt-BR)'),
                      trailing: selectedVoice == null
                          ? Icon(
                              Icons.check_circle_rounded,
                              color: theme.colorScheme.primary,
                            )
                          : null,
                      onTap: () => _setVoice(null),
                    ),
                    const Divider(height: 1),
                    for (final voice in _voices!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          voice.locale.toLowerCase().startsWith('pt')
                              ? Icons.record_voice_over_rounded
                              : Icons.translate_rounded,
                        ),
                        title: Text(
                          voice.displayLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(voice.locale),
                        trailing: selectedVoice == voice.name
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: theme.colorScheme.primary,
                              )
                            : null,
                        onTap: () => _setVoice(voice.name),
                      ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }
}
