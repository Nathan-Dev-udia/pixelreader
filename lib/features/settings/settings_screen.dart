import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/app_update_service.dart';
import '../../core/services/firebase_sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/book.dart';
import '../auth/cloud_login_screen.dart';
import '../folders/folders_screen.dart';
import '../update/app_update_dialog.dart';

/// Tela de perfil, ajustes visuais e manutenção do aplicativo.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  String _foldersSummary() {
    final count = settingsController.watchedFolders.length;
    if (count == 0) {
      return 'Nenhuma pasta selecionada';
    }
    return count == 1 ? '1 pasta selecionada' : '$count pastas selecionadas';
  }

  String _hiddenBooksSummary(List<Book> hiddenBooks) {
    if (hiddenBooks.isEmpty) {
      return 'Nenhum livro oculto da biblioteca';
    }
    if (hiddenBooks.length == 1) {
      return '1 livro oculto (toque para restaurar)';
    }
    return '${hiddenBooks.length} livros ocultos (toque para restaurar)';
  }

  Future<void> _openHiddenBooksSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) =>
          _HiddenBooksSheet(libraryController: libraryController),
    );
  }

  Future<void> _confirmResetKeepProgress(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Limpar biblioteca?'),
        content: const Text(
          'A lista atual de livros e as pastas selecionadas serão limpas para que você escolha exatamente quais pastas deseja ler.\n\nSeu progresso de leitura, metadados, capas personalizadas, favoritos e prateleiras ficam preservados e voltam automaticamente quando o arquivo aparecer em uma pasta selecionada.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Limpar biblioteca'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await libraryController.resetLibraryKeepProgress();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Biblioteca limpa! Escolha suas pastas em Pastas de leitura.',
          ),
        ),
      );
    }
  }

  Future<void> _confirmResetCompletely(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Resetar tudo?'),
        content: const Text(
          'Isso removerá todos os livros indexados, pastas selecionadas, progresso de leitura, metadados buscados e histórico salvo. Os arquivos originais do telefone não serão apagados.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Resetar tudo'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await libraryController.resetLibraryCompletely();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Biblioteca e progresso resetados.')),
      );
    }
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
        final hiddenBooks = libraryController.hiddenBooks;
        return Scaffold(
          appBar: AppBar(title: const Text('Perfil')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              Text(
                'Conta e backup na nuvem',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              _CloudSyncCard(
                settingsController: settingsController,
                libraryController: libraryController,
              ),
              const SizedBox(height: 16),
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
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.visibility_off_outlined,
                    color: colorScheme.primary,
                  ),
                  title: const Text('Livros ocultos'),
                  subtitle: Text(_hiddenBooksSummary(hiddenBooks)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _openHiddenBooksSheet(context),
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
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: AppThemeStyle.values.map((style) {
                          final selected =
                              settingsController.appThemeStyle == style;
                          final icon = switch (style) {
                            AppThemeStyle.system => Icons.brightness_auto_outlined,
                            AppThemeStyle.day => Icons.light_mode_outlined,
                            AppThemeStyle.paper => Icons.menu_book_outlined,
                            AppThemeStyle.dark => Icons.dark_mode_outlined,
                          };
                          return ChoiceChip(
                            selected: selected,
                            avatar: Icon(icon, size: 17),
                            label: Text(style.label),
                            onSelected: (_) {
                              settingsController.setAppThemeStyle(style);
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
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.restart_alt_rounded,
                    color: colorScheme.primary,
                  ),
                  title: const Text('Limpar biblioteca (manter progresso)'),
                  subtitle: const Text(
                    'Limpa a lista e pastas selecionadas preservando onde parou, metadados e prateleiras quando os arquivos voltarem.',
                  ),
                  onTap: () => _confirmResetKeepProgress(context),
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.delete_sweep_outlined,
                    color: colorScheme.error,
                  ),
                  title: Text(
                    'Resetar biblioteca (apagar progresso)',
                    style: TextStyle(color: colorScheme.error),
                  ),
                  subtitle: const Text(
                    'Apaga indexação, progresso de leitura e metadados salvos no aplicativo.',
                  ),
                  onTap: () => _confirmResetCompletely(context),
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
      if (AppUpdateService.isPlayInAppUpdateEnabled) {
        final info = await _updateService.checkPlayStoreUpdate();
        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        switch (info.status) {
          case PlayUpdateCheckStatus.downloaded:
            messenger.showSnackBar(
              SnackBar(
                content: const Text(
                  'Atualização baixada e pronta para instalar.',
                ),
                action: SnackBarAction(
                  label: 'Reiniciar',
                  onPressed: () {
                    _updateService.completePlayStoreUpdate();
                  },
                ),
              ),
            );
          case PlayUpdateCheckStatus.updateAvailable:
          case PlayUpdateCheckStatus.inProgress:
            await _updateService.startPlayStoreUpdate(
              immediate: info.status == PlayUpdateCheckStatus.inProgress,
            );
          case PlayUpdateCheckStatus.upToDate:
            messenger.showSnackBar(
              const SnackBar(
                content: Text(
                  'Você já está na versão mais recente da Google Play.',
                ),
              ),
            );
          case PlayUpdateCheckStatus.notOwned:
            messenger.showSnackBar(
              SnackBar(
                content: const Text(
                  'Atualização automática disponível apenas em versões instaladas pela Google Play.',
                ),
                action: SnackBarAction(
                  label: 'Abrir Play Store',
                  onPressed: () {
                    _updateService.openPlayStorePage();
                  },
                ),
              ),
            );
          case PlayUpdateCheckStatus.error:
          case PlayUpdateCheckStatus.disabled:
            messenger.showSnackBar(
              SnackBar(
                content: const Text(
                  'Não foi possível verificar atualizações na Google Play agora.',
                ),
                action: SnackBarAction(
                  label: 'Abrir Play Store',
                  onPressed: () {
                    _updateService.openPlayStorePage();
                  },
                ),
              ),
            );
        }
        return;
      }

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
          if (AppUpdateService.isSelfUpdateEnabled ||
              AppUpdateService.isPlayInAppUpdateEnabled) ...<Widget>[
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                Icons.system_update_outlined,
                color: colorScheme.primary,
              ),
              title: const Text('Verificar atualizações'),
              subtitle: Text(
                AppUpdateService.isPlayInAppUpdateEnabled
                    ? 'Verifica novas versões disponíveis na Google Play Store.'
                    : 'Busca novas versões publicadas no GitHub Releases.',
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
        ],
      ),
    );
  }
}

class _CloudSyncCard extends StatelessWidget {
  const _CloudSyncCard({
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  String _formatLastSync(DateTime dt) {
    final now = DateTime.now();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    if (sameDay) {
      return 'Hoje às $hh:$mm';
    }
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$dd/$mo às $hh:$mm';
  }

  Future<void> _handleSignIn(
    BuildContext context,
    FirebaseSyncService syncService,
  ) async {
    syncService.attachControllers(
      libraryController: libraryController,
      settingsController: settingsController,
    );
    final ok = await syncService.signInWithGoogle(
      onAccountSwitchConfirm: (label) =>
          showAccountSwitchDialog(context, label),
    );
    if (!context.mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Conta conectada! Backup na nuvem sincronizado.'),
        ),
      );
    } else if (syncService.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(syncService.lastError!)),
      );
    }
  }

  Future<void> _handleSignOut(
    BuildContext context,
    FirebaseSyncService syncService,
  ) async {
    await settingsController.setSkippedCloudLogin(true);
    await syncService.signOut();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Conta desconectada. Seus dados locais continuam salvos no aparelho.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final syncService = FirebaseSyncService.instance;
    return AnimatedBuilder(
      animation: syncService,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;

        if (!syncService.isSignedIn) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.cloud_upload_outlined,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Sincronizar na nuvem',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Seus livros continuam salvos localmente. Conecte sua conta Google (Gmail) para fazer backup automático de metadados, progresso, retrospectiva anual, prateleiras, citações e lista de desejos.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (syncService.lastError != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      syncService.lastError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: syncService.isBusy
                        ? null
                        : () => _handleSignIn(context, syncService),
                    icon: syncService.isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login_rounded, size: 18),
                    label: Text(
                      syncService.isBusy
                          ? 'Conectando...'
                          : 'Entrar com Google',
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final photoUrl = syncService.userPhotoUrl;
        final displayName = syncService.userDisplayName?.trim();
        final email = syncService.userEmail?.trim();
        final lastSyncedAt = syncService.lastSyncedAt;

        final statusText = syncService.isSyncing
            ? 'Sincronizando com a nuvem...'
            : lastSyncedAt != null
            ? 'Última sincronização: ${_formatLastSync(lastSyncedAt)}'
            : syncService.hasPendingPush
            ? 'Alterações locais aguardando internet para sincronizar.'
            : 'Sincronização automática ativada quando houver internet.';

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: colorScheme.primaryContainer,
                      foregroundImage:
                          (photoUrl != null && photoUrl.isNotEmpty)
                          ? NetworkImage(photoUrl)
                          : null,
                      onForegroundImageError:
                          (photoUrl != null && photoUrl.isNotEmpty)
                          ? (_, _) {}
                          : null,
                      child: Icon(
                        Icons.person_outline_rounded,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            (displayName != null && displayName.isNotEmpty)
                                ? displayName
                                : 'Conta Google conectada',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (email != null && email.isNotEmpty)
                            Text(
                              email,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    if (syncService.isSyncing)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  statusText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (syncService.lastError != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    syncService.lastError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: syncService.isBusy
                        ? null
                        : () => _handleSignOut(context, syncService),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Sair'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HiddenBooksSheet extends StatelessWidget {
  const _HiddenBooksSheet({
    required this.libraryController,
  });

  final LibraryController libraryController;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: libraryController,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;
        final hiddenBooks = libraryController.hiddenBooks;

        return SafeArea(
          top: false,
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.55,
            minChildSize: 0.35,
            maxChildSize: 0.88,
            builder: (context, scrollController) {
              return Column(
                children: <Widget>[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Livros ocultos',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontFamily: 'serif',
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                hiddenBooks.isEmpty
                                    ? 'Nenhum livro oculto no momento'
                                    : '${hiddenBooks.length} ${hiddenBooks.length == 1 ? 'item oculto' : 'itens ocultos'}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (hiddenBooks.isNotEmpty)
                          TextButton.icon(
                            onPressed: () =>
                                libraryController.restoreAllHiddenBooks(),
                            icon: const Icon(Icons.visibility_outlined, size: 18),
                            label: const Text('Restaurar todos'),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: hiddenBooks.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'Quando você ocultar um PDF ou EPUB da biblioteca, ele aparecerá aqui para ser restaurado a qualquer momento.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollController,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            itemCount: hiddenBooks.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 4),
                            itemBuilder: (context, index) {
                              final book = hiddenBooks[index];
                              return Card(
                                elevation: 0,
                                color: colorScheme.surfaceContainerLow,
                                child: ListTile(
                                  leading: Icon(
                                    book.format == BookFormat.epub
                                        ? Icons.menu_book_outlined
                                        : Icons.picture_as_pdf_outlined,
                                    color: colorScheme.primary,
                                  ),
                                  title: Text(
                                    book.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${book.folderName} • ${book.formatLabel} • ${book.formattedSize}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: FilledButton.tonal(
                                    onPressed: () => libraryController
                                        .restoreHiddenBook(book),
                                    child: const Text('Restaurar'),
                                  ),
                                ),
                              );
                            },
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
}
