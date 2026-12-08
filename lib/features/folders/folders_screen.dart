import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/folder_picker_service.dart';
import '../../core/services/saf_storage_service.dart';

/// Tela para gerenciar as pastas selecionadas para leitura.
class FoldersScreen extends StatelessWidget {
  const FoldersScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  Future<void> _pickFolder(BuildContext context) async {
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
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Foco e privacidade',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFamily: 'serif',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Escolha exatamente as pastas onde estão seus PDFs e EPUBs. O aplicativo lê apenas os diretórios autorizados por você, mantendo a biblioteca rápida e organizada.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface.withValues(alpha: 0.78),
                        ),
                      ),
                    ],
                  ),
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
                          'Nenhuma pasta adicionada ainda',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Toque em "Adicionar pasta" para escolher onde seus PDFs e EPUBs ficam salvos.',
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
                          SafStorageService.formatFolderTitle(folder),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          SafStorageService.formatFolderSubtitle(folder),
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
