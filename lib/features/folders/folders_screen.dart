import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/folder_picker_service.dart';
import '../../core/services/permission_service.dart';

/// Tela para gerenciar as pastas monitoradas e a opção de varredura completa.
class FoldersScreen extends StatelessWidget {
  const FoldersScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  Future<void> _pickFolder(BuildContext context) async {
    if (!libraryController.hasPermission) {
      final granted = await libraryController.requestPermissionAndScan();
      if (!granted) {
        if (context.mounted) {
          _showPermissionSnackBar(context);
        }
        return;
      }
    }

    final selectedDir = await FolderPickerService.pickFolderPath();
    if (selectedDir == null) return;

    final added = await settingsController.addWatchedFolder(selectedDir);
    if (!added) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Esta pasta já está na sua lista.')),
        );
      }
      return;
    }

    await libraryController.refreshLibrary();
  }

  void _showPermissionSnackBar(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Permita o acesso aos arquivos para ler os PDFs das pastas.',
        ),
        action: SnackBarAction(
          label: 'Configurações',
          onPressed: PermissionService.openSettings,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        settingsController,
        libraryController,
      ]),
      builder: (context, _) {
        final folders = settingsController.watchedFolders;
        final scanAll = settingsController.scanAllStorage;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Pastas de leitura'),
            actions: <Widget>[
              IconButton(
                tooltip: 'Atualizar biblioteca',
                onPressed: libraryController.isScanning
                    ? null
                    : libraryController.refreshLibrary,
                icon: libraryController.isScanning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _pickFolder(context),
            icon: const Icon(Icons.create_new_folder_outlined),
            label: const Text('Adicionar pasta'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: <Widget>[
              if (!libraryController.hasPermission) ...<Widget>[
                Card(
                  color: colorScheme.errorContainer.withValues(alpha: 0.45),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.folder_off_outlined,
                              color: colorScheme.error,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Permissão de armazenamento necessária',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Para ler PDFs nas pastas escolhidas, conceda acesso aos arquivos do dispositivo.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonal(
                          onPressed: () async {
                            final ok = await libraryController
                                .requestPermissionAndScan();
                            if (!ok && context.mounted) {
                              _showPermissionSnackBar(context);
                            }
                          },
                          child: const Text('Conceder permissão'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Foco e velocidade',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFamily: 'serif',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Diferente de leitores que buscam o celular inteiro por padrão, aqui você escolhe exatamente onde estão seus livros e apostilas.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface.withValues(alpha: 0.78),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: SwitchListTile(
                  value: scanAll,
                  onChanged: (enabled) async {
                    if (enabled && !libraryController.hasPermission) {
                      final ok =
                          await libraryController.requestPermissionAndScan();
                      if (!ok) {
                        if (context.mounted) {
                          _showPermissionSnackBar(context);
                        }
                        return;
                      }
                    }
                    await settingsController.setScanAllStorage(enabled);
                    await libraryController.refreshLibrary();
                  },
                  title: const Text('Ler todos os documentos'),
                  subtitle: const Text(
                    'Busca PDFs e EPUBs em todo o armazenamento interno (pode ficar mais lento se houver muitos arquivos).',
                  ),
                  secondary: const Icon(Icons.storage_rounded),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Pastas selecionadas (${folders.length})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${libraryController.allBooks.length} documento(s)',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (folders.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: <Widget>[
                        Icon(
                          Icons.folder_open_rounded,
                          size: 36,
                          color: colorScheme.primary.withValues(alpha: 0.8),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          scanAll
                              ? 'Varredura completa ativada'
                              : 'Nenhuma pasta adicionada ainda',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          scanAll
                              ? 'Você também pode adicionar pastas específicas para quando quiser desativar a varredura completa.'
                              : 'Toque em "Adicionar pasta" para escolher onde seus PDFs ficam salvos.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...folders.map(
                  (folder) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.folder_rounded,
                          color: colorScheme.primary,
                        ),
                        title: Text(
                          folder.split('/').where((e) => e.isNotEmpty).last,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          folder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: 'Remover pasta',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            await settingsController.removeWatchedFolder(folder);
                            await libraryController.refreshLibrary();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
