import 'package:flutter/material.dart';

import '../../../controllers/settings_controller.dart';
import '../../../core/services/edge_tts_client.dart';
import '../../../core/services/piper_voice_manager.dart';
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
    final speedLabel =
        '${state.rate.toStringAsFixed(state.rate % 1 == 0 ? 1 : 2)}x';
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
                            state.engine == 'edge'
                                ? Icons.cloud_queue_rounded
                                : Icons.graphic_eq_rounded,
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
                        maxLines: state.status == TtsStatus.error ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: state.status == TtsStatus.error
                              ? Theme.of(context).colorScheme.error
                              : fg.withValues(alpha: 0.85),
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
                        'Vozes',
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

/// Painel modal organizado por idioma e motor (Microsoft Neural Online,
/// Piper Neural Offline e vozes nativas do sistema Android).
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

  TtsLanguageGroup _selectedLanguage = TtsLanguageGroup.ptBr;
  List<TtsVoiceInfo> _systemVoices = const <TtsVoiceInfo>[];
  Set<String> _installedPiperIds = <String>{};
  List<PiperVoiceModel> _customPiperModels = const <PiperVoiceModel>[];
  final Map<String, double> _downloadingProgress = <String, double>{};
  bool _loadingVoices = true;
  bool _importingCustom = false;

  @override
  void initState() {
    super.initState();
    _syncSelectedLanguageFromCurrentVoice();
    _loadAllVoiceData();
  }

  void _syncSelectedLanguageFromCurrentVoice() {
    final engine = widget.settingsController.ttsEngine;
    final voiceName = widget.settingsController.ttsVoiceName;
    if (voiceName == null) return;
    if (engine == 'edge') {
      for (final voice in kEdgeTtsVoices) {
        if (voice.id == voiceName) {
          _selectedLanguage = voice.languageGroup;
          return;
        }
      }
    } else if (engine == 'piper') {
      for (final model in kPiperVoiceCatalog) {
        if (model.id == voiceName) {
          _selectedLanguage = model.languageGroup;
          return;
        }
      }
    }
  }

  Future<void> _loadAllVoiceData() async {
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      TtsService.instance.getVoices(),
      PiperVoiceManager.instance.listInstalledModelIds(),
      PiperVoiceManager.instance.listCustomModels(),
    ]);
    if (!mounted) return;
    setState(() {
      _systemVoices = results[0] as List<TtsVoiceInfo>;
      _installedPiperIds = results[1] as Set<String>;
      _customPiperModels = results[2] as List<PiperVoiceModel>;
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

  Future<void> _selectVoice({
    required String engine,
    required String? voiceName,
  }) async {
    await widget.settingsController.setTtsEngine(engine);
    await widget.settingsController.setTtsVoiceName(voiceName);
    await TtsService.instance.setEngineAndVoice(
      engine: engine,
      voiceName: voiceName,
    );
  }

  Future<void> _downloadPiperModel(PiperVoiceModel model) async {
    if (_downloadingProgress.containsKey(model.id)) return;
    setState(() {
      _downloadingProgress[model.id] = 0.0;
    });

    try {
      await PiperVoiceManager.instance.downloadModel(
        model,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _downloadingProgress[model.id] = progress;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloadingProgress.remove(model.id);
        _installedPiperIds = Set<String>.from(_installedPiperIds)..add(model.id);
      });
      await _selectVoice(engine: 'piper', voiceName: model.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${model.name} pronta para uso offline.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _downloadingProgress.remove(model.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao baixar ${model.name}: $error')),
      );
    }
  }

  Future<void> _deletePiperModel(PiperVoiceModel model) async {
    await PiperVoiceManager.instance.deleteModel(model.id);
    if (!mounted) return;
    setState(() {
      _installedPiperIds = Set<String>.from(_installedPiperIds)
        ..remove(model.id);
      _customPiperModels = _customPiperModels
          .where((item) => item.id != model.id)
          .toList(growable: false);
    });
    if (widget.settingsController.ttsEngine == 'piper' &&
        widget.settingsController.ttsVoiceName == model.id) {
      await _selectVoice(engine: 'system', voiceName: null);
    }
  }

  Future<void> _importCustomPiperModel() async {
    if (_importingCustom) return;
    setState(() => _importingCustom = true);
    try {
      final imported = await PiperVoiceManager.instance.importCustomModel();
      if (imported == null || !mounted) return;
      await _loadAllVoiceData();
      if (!mounted) return;
      await _selectVoice(engine: 'piper', voiceName: imported.id);
      if (mounted) {
        setState(() {
          _selectedLanguage = imported.languageGroup;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Voz "${imported.name}" importada!')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$error'.replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _importingCustom = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.settingsController,
      builder: (context, _) {
        final rate = widget.settingsController.ttsRate;
        final pitch = widget.settingsController.ttsPitch;
        final activeEngine = widget.settingsController.ttsEngine;
        final selectedVoice = widget.settingsController.ttsVoiceName;
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;

        final edgeVoices = kEdgeTtsVoices
            .where((voice) => voice.languageGroup == _selectedLanguage)
            .toList(growable: false);

        final piperVoices = <PiperVoiceModel>[
          ..._customPiperModels.where(
            (voice) => voice.languageGroup == _selectedLanguage,
          ),
          ...kPiperVoiceCatalog.where(
            (voice) => voice.languageGroup == _selectedLanguage,
          ),
        ];

        final systemVoicesForLang = _systemVoices
            .where(
              (voice) =>
                  TtsLanguageGroup.fromLocale(voice.locale) == _selectedLanguage,
            )
            .toList(growable: false);

        return SafeArea(
          top: false,
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            minChildSize: 0.48,
            maxChildSize: 0.94,
            builder: (context, scrollController) {
              return ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                children: <Widget>[
                  Text(
                    'Vozes e Ritmo',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: 'serif',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text('Velocidade', style: theme.textTheme.titleSmall),
                      Text(
                        '${rate.toStringAsFixed(2)}x',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colorScheme.primary,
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
                    onChanged: _setRate,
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
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text('Tom da voz', style: theme.textTheme.titleSmall),
                      Text(
                        pitch.toStringAsFixed(2),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colorScheme.primary,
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
                    onChanged: _setPitch,
                  ),
                  const SizedBox(height: 14),
                  Text('Idioma das vozes', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: TtsLanguageGroup.values.map((group) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(group.label),
                            selected: _selectedLanguage == group,
                            onSelected: (_) {
                              setState(() {
                                _selectedLanguage = group;
                              });
                            },
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ),

                  // ── Seção 1: Microsoft Neural (Online) ───────────────────────
                  if (edgeVoices.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 20),
                    _SectionHeader(
                      icon: Icons.cloud_queue_rounded,
                      title: 'Microsoft Neural (Natural)',
                      badgeText: 'Requer internet',
                      badgeColor: colorScheme.tertiaryContainer,
                      badgeTextColor: colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.tertiaryContainer.withValues(
                          alpha: 0.4,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.wifi_rounded,
                            size: 16,
                            color: colorScheme.onTertiaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Vozes gratuitas muito naturais, mas precisam de internet ativa para gerar o áudio.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onTertiaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final voice in edgeVoices)
                      _VoiceOptionTile(
                        leadingIcon: Icons.record_voice_over_rounded,
                        title: voice.name,
                        subtitle: voice.description,
                        selected: activeEngine == 'edge' &&
                            selectedVoice == voice.id,
                        onTap: () => _selectVoice(
                          engine: 'edge',
                          voiceName: voice.id,
                        ),
                      ),
                  ],

                  // ── Seção 2: Piper Neural (Offline • Baixável) ───────────────
                  const SizedBox(height: 20),
                  _SectionHeader(
                    icon: Icons.downloading_rounded,
                    title: 'Vozes Neurais Piper',
                    badgeText: '100% offline',
                    badgeColor: colorScheme.primaryContainer,
                    badgeTextColor: colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(height: 6),
                  if (piperVoices.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Nenhum modelo pré-selecionado para este idioma. Você ainda pode importar um pacote Piper (.tar.bz2) abaixo.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    for (final model in piperVoices)
                      _buildPiperTile(
                        model: model,
                        isInstalled: _installedPiperIds.contains(model.id),
                        downloadProgress: _downloadingProgress[model.id],
                        isSelected: activeEngine == 'piper' &&
                            selectedVoice == model.id,
                      ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _importingCustom ? null : _importCustomPiperModel,
                    icon: _importingCustom
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.folder_zip_outlined, size: 18),
                    label: Text(
                      _importingCustom
                          ? 'Importando modelo...'
                          : 'Importar modelo Piper (.tar.bz2)',
                    ),
                  ),

                  // ── Seção 3: Vozes do Sistema Android ────────────────────────
                  const SizedBox(height: 22),
                  _SectionHeader(
                    icon: Icons.phone_android_rounded,
                    title: 'Vozes do Sistema (Android)',
                    badgeText: 'Offline • Já no aparelho',
                    badgeColor: colorScheme.secondaryContainer,
                    badgeTextColor: colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(height: 6),
                  if (_selectedLanguage == TtsLanguageGroup.ptBr)
                    _VoiceOptionTile(
                      leadingIcon: Icons.auto_awesome_outlined,
                      title: 'Padrão automático do Android',
                      subtitle: 'Português (Brasil)',
                      selected:
                          activeEngine == 'system' && selectedVoice == null,
                      onTap: () => _selectVoice(
                        engine: 'system',
                        voiceName: null,
                      ),
                    ),
                  if (_loadingVoices)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (systemVoicesForLang.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Nenhuma voz nativa instalada neste idioma.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    for (final voice in systemVoicesForLang)
                      _VoiceOptionTile(
                        leadingIcon: voice.isNetwork
                            ? Icons.cloud_outlined
                            : Icons.record_voice_over_outlined,
                        title: formatFriendlySystemVoiceName(voice),
                        subtitle:
                            '${voice.locale}${voice.isNetwork ? ' • Requer internet' : ''}',
                        selected: activeEngine == 'system' &&
                            selectedVoice == voice.name,
                        onTap: () => _selectVoice(
                          engine: 'system',
                          voiceName: voice.name,
                        ),
                      ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildPiperTile({
    required PiperVoiceModel model,
    required bool isInstalled,
    required double? downloadProgress,
    required bool isSelected,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: isSelected
          ? colorScheme.primaryContainer.withValues(alpha: 0.45)
          : colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  isInstalled
                      ? Icons.spatial_audio_off_rounded
                      : Icons.cloud_download_outlined,
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: isInstalled
                        ? () => _selectVoice(engine: 'piper', voiceName: model.id)
                        : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          model.name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isInstalled
                              ? '${model.description} • Instalada'
                              : '${model.description} • ${model.sizeLabel}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (downloadProgress != null)
                  SizedBox(
                    width: 48,
                    child: Text(
                      '${(downloadProgress * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                      ),
                    ),
                  )
                else if (isInstalled) ...<Widget>[
                  if (isSelected)
                    Icon(
                      Icons.check_circle_rounded,
                      color: colorScheme.primary,
                    )
                  else
                    TextButton(
                      onPressed: () =>
                          _selectVoice(engine: 'piper', voiceName: model.id),
                      child: const Text('Usar'),
                    ),
                  IconButton(
                    tooltip: 'Remover voz baixada',
                    onPressed: () => _deletePiperModel(model),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ] else
                  FilledButton.tonal(
                    onPressed: () => _downloadPiperModel(model),
                    child: const Text('Baixar'),
                  ),
              ],
            ),
            if (downloadProgress != null) ...<Widget>[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: downloadProgress > 0 ? downloadProgress : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.badgeText,
    required this.badgeColor,
    required this.badgeTextColor,
  });

  final IconData icon;
  final String title;
  final String badgeText;
  final Color badgeColor;
  final Color badgeTextColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: badgeColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            badgeText,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: badgeTextColor,
            ),
          ),
        ),
      ],
    );
  }
}

class _VoiceOptionTile extends StatelessWidget {
  const _VoiceOptionTile({
    required this.leadingIcon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData leadingIcon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 3),
      color: selected
          ? colorScheme.primaryContainer.withValues(alpha: 0.45)
          : colorScheme.surfaceContainerLow,
      child: ListTile(
        dense: true,
        leading: Icon(
          leadingIcon,
          color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: selected
            ? Icon(Icons.check_circle_rounded, color: colorScheme.primary)
            : null,
        onTap: onTap,
      ),
    );
  }
}
