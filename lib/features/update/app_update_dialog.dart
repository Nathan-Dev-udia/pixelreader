import 'package:flutter/material.dart';

import '../../core/services/app_update_service.dart';

/// Remove links automáticos de "Full Changelog" e limpa marcadores Markdown
/// para exibir notas legíveis nos diálogos de atualização.
String formatReleaseNotesForDisplay(String raw) {
  final lines = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final cleaned = <String>[];

  for (final line in lines) {
    var trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (RegExp(
      r'^\*{0,2}Full Changelog\*{0,2}:',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      continue;
    }
    trimmed = trimmed.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
    trimmed = trimmed.replaceFirst(RegExp(r'^>\s*'), '');
    trimmed = trimmed.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((?:[^)]+)\)'),
      (match) => match.group(1)!,
    );
    trimmed = trimmed.replaceAll('**', '').replaceAll('`', '');
    if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
      trimmed = '• ${trimmed.substring(2).trim()}';
    }
    trimmed = trimmed.trim();
    if (trimmed.isNotEmpty) {
      cleaned.add(trimmed);
    }
  }

  return cleaned.join('\n').trim();
}

enum _UpdateDialogPhase { ready, downloading, permissionRequired, error }

/// Diálogo exibido quando uma nova versão do PixelReader está disponível no GitHub Releases.
class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.updateInfo,
    required this.updateService,
  });

  final AppUpdateInfo updateInfo;
  final AppUpdateService updateService;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  _UpdateDialogPhase _phase = _UpdateDialogPhase.ready;
  double _progress = 0;
  int _receivedBytes = 0;
  int? _totalBytes;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _totalBytes = widget.updateInfo.assetSizeBytes;
  }

  Future<void> _startDownloadAndInstall() async {
    if (_phase == _UpdateDialogPhase.downloading) return;
    setState(() {
      _phase = _UpdateDialogPhase.downloading;
      _progress = 0;
      _receivedBytes = 0;
      _totalBytes = widget.updateInfo.assetSizeBytes;
      _errorMessage = null;
    });

    try {
      final launched = await widget.updateService.downloadAndInstall(
        widget.updateInfo,
        onProgress: (progress, received, total) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
            _receivedBytes = received;
            if (total != null && total > 0) {
              _totalBytes = total;
            }
          });
        },
      );
      if (!mounted) return;
      if (launched) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _phase = _UpdateDialogPhase.permissionRequired);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdateDialogPhase.error;
        _errorMessage = e.toString();
      });
    }
  }

  String _formatProgressText() {
    final receivedMb = (_receivedBytes / (1024 * 1024)).toStringAsFixed(1);
    final total = _totalBytes;
    if (total != null && total > 0) {
      final percent = (_progress * 100).round().clamp(0, 100);
      final totalMb = (total / (1024 * 1024)).toStringAsFixed(1);
      return '$percent% • $receivedMb MB / $totalMb MB';
    }
    return '$receivedMb MB baixados...';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final update = widget.updateInfo;
    final formattedNotes = formatReleaseNotesForDisplay(update.releaseNotes);
    final notes = formattedNotes.isEmpty
        ? 'Nova versão disponível (${update.assetName}) com melhorias e correções na leitura.'
        : formattedNotes;

    final bodyText = switch (_phase) {
      _UpdateDialogPhase.ready => notes,
      _UpdateDialogPhase.permissionRequired =>
        'Permissão necessária: habilite "Instalar apps desconhecidos" para o PixelReader nas configurações do Android e tente novamente.',
      _UpdateDialogPhase.error =>
        'Não foi possível concluir a atualização:\n${_errorMessage ?? "Erro desconhecido"}',
      _UpdateDialogPhase.downloading => '',
    };

    return PopScope(
      canPop: _phase != _UpdateDialogPhase.downloading,
      child: AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        title: Row(
          children: <Widget>[
            Icon(
              Icons.system_update_rounded,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _phase == _UpdateDialogPhase.downloading
                    ? 'Baixando atualização'
                    : 'Nova atualização',
                style: theme.textTheme.titleLarge?.copyWith(fontSize: 19),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                update.latestTag,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Instalada: v${update.currentVersion}  •  Nova: ${update.releaseName}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              if (_phase == _UpdateDialogPhase.downloading) ...<Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    value: _progress > 0 ? _progress : null,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _formatProgressText(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'A instalação abrirá automaticamente ao concluir.',
                  style: theme.textTheme.bodySmall,
                ),
              ] else
                Container(
                  constraints: const BoxConstraints(maxHeight: 210),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colorScheme.outline.withValues(alpha: 0.55),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      bodyText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.42,
                        color: (_phase == _UpdateDialogPhase.error ||
                                _phase ==
                                    _UpdateDialogPhase.permissionRequired)
                            ? colorScheme.error
                            : colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: _phase == _UpdateDialogPhase.downloading
            ? null
            : <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Depois'),
                ),
                FilledButton.icon(
                  onPressed: _startDownloadAndInstall,
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: Text(
                    _phase == _UpdateDialogPhase.ready
                        ? 'Atualizar agora'
                        : 'Tentar novamente',
                  ),
                ),
              ],
      ),
    );
  }
}

/// Tela/diálogo exibido automaticamente após abrir o app recém-atualizado,
/// destacando as novidades da versão instalada.
class WhatsNewDialog extends StatelessWidget {
  const WhatsNewDialog({
    super.key,
    required this.info,
  });

  final WhatsNewInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final formattedNotes = formatReleaseNotesForDisplay(info.releaseNotes);
    final notes = formattedNotes.isEmpty
        ? 'Melhorias de desempenho, estabilidade e refinamentos na leitura.'
        : formattedNotes;

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      title: Row(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset(
              'assets/images/app_logo.png',
              width: 32,
              height: 32,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Novidades da atualização',
              style: theme.textTheme.titleLarge?.copyWith(fontSize: 19),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    info.versionLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    info.releaseName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'O que há de novo',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 240),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colorScheme.outline.withValues(alpha: 0.55),
                ),
              ),
              child: SingleChildScrollView(
                child: Text(
                  notes,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Começar a ler'),
        ),
      ],
    );
  }
}
