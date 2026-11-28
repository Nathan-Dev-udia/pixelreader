import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/app_update_service.dart';
import '../../core/theme/app_theme.dart';
import '../folders/folders_screen.dart';
import '../update/app_update_dialog.dart';

/// Tela de ajustes visuais e manutenção do aplicativo.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  String _foldersSummary() {
    if (settingsController.scanAllStorage) {
      return 'Lendo todos os documentos do dispositivo';
    }
    final count = settingsController.watchedFolders.length;
    if (count == 0) {
      return 'Nenhuma pasta selecionada';
    }
    return count == 1 ? '1 pasta selecionada' : '$count pastas selecionadas';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: settingsController,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(title: const Text('Ajustes')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              Text(
                'Biblioteca e pastas',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.folder_open_rounded,
                    color: colorScheme.primary,
                  ),
                  title: const Text('Pastas de leitura'),
                  subtitle: Text(_foldersSummary()),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (context) => FoldersScreen(
                          settingsController: settingsController,
                          libraryController: libraryController,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Aparência da interface',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'Tema do aplicativo',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<ThemeMode>(
                        segments: const <ButtonSegment<ThemeMode>>[
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.system,
                            label: Text('Sistema'),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.light,
                            label: Text('Papel'),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.dark,
                            label: Text('Escuro'),
                          ),
                        ],
                        selected: <ThemeMode>{settingsController.appThemeMode},
                        onSelectionChanged: (selection) {
                          settingsController.setAppThemeMode(selection.first);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Leitor de PDF',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'Tema padrão de leitura',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Você também pode alternar rapidamente durante a leitura.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ReadingTheme.values.map((readingTheme) {
                          final selected =
                              settingsController.readingTheme == readingTheme;
                          return ChoiceChip(
                            selected: selected,
                            avatar: CircleAvatar(
                              backgroundColor: readingTheme.swatchColor,
                              radius: 9,
                            ),
                            label: Text(readingTheme.label),
                            onSelected: (_) {
                              settingsController.setReadingTheme(readingTheme);
                            },
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Armazenamento e cache',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.cleaning_services_outlined,
                    color: colorScheme.primary,
                  ),
                  title: const Text('Limpar cache de capas'),
                  subtitle: const Text(
                    'Remove miniaturas salvas em disco; elas serão recriadas conforme exibidas.',
                  ),
                  onTap: () async {
                    await libraryController.clearCoverCache();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Cache de capas limpo com sucesso.'),
                        ),
                      );
                    }
                  },
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Sobre',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const _AboutAndUpdateCard(),
            ],
          ),
        );
      },
    );
  }
}

class _AboutAndUpdateCard extends StatefulWidget {
  const _AboutAndUpdateCard();

  @override
  State<_AboutAndUpdateCard> createState() => _AboutAndUpdateCardState();
}

class _AboutAndUpdateCardState extends State<_AboutAndUpdateCard> {
  final AppUpdateService _updateService = AppUpdateService();
  late final Future<String> _versionFuture;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _versionFuture = _updateService.getInstalledVersionLabel();
  }

  Future<void> _checkUpdates() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final info = await _updateService.checkForUpdate();
      if (!mounted) return;
      if (info.hasUpdate) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AppUpdateDialog(
            updateInfo: info,
            updateService: _updateService,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Você já está na versão mais recente (v${info.currentVersion}).',
            ),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível verificar atualizações agora. Confira sua conexão.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: <Widget>[
          FutureBuilder<String>(
            future: _versionFuture,
            builder: (context, snapshot) {
              final versionLabel = snapshot.data ?? 'v1.0.0+1';
              return ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    'assets/images/app_logo.png',
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                  ),
                ),
                title: const Text('PixelReader'),
                subtitle: Text(
                  '$versionLabel • Leitor offline de PDF e EPUB para Android.',
                ),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(
              Icons.system_update_outlined,
              color: colorScheme.primary,
            ),
            title: const Text('Verificar atualizações'),
            subtitle: const Text(
              'Busca novas versões publicadas no GitHub Releases.',
            ),
            trailing: _checking
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right_rounded),
            onTap: _checking ? null : _checkUpdates,
          ),
        ],
      ),
    );
  }
}
