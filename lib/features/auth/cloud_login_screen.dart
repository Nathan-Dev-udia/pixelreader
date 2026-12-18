import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/firebase_sync_service.dart';

/// Pergunta ao usuário o que fazer com os dados locais ao trocar para uma
/// conta Google diferente da última conta sincronizada no aparelho.
Future<AccountSwitchChoice> showAccountSwitchDialog(
  BuildContext context,
  String accountLabel,
) async {
  if (!context.mounted) return AccountSwitchChoice.cancel;
  final choice = await showDialog<AccountSwitchChoice>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(
        Icons.manage_accounts_outlined,
        color: Theme.of(dialogContext).colorScheme.primary,
        size: 32,
      ),
      title: const Text('Trocar de conta?'),
      content: Text(
        'Você está entrando como $accountLabel, que é diferente da última conta sincronizada neste aparelho.\n\n'
        'Seus arquivos PDF e EPUB do dispositivo nunca são apagados. Como deseja prosseguir com prateleiras, progresso, citações e lista de desejos?',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(AccountSwitchChoice.cancel),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(
            dialogContext,
          ).pop(AccountSwitchChoice.mergeWithLocal),
          child: const Text('Mesclar dados'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            dialogContext,
          ).pop(AccountSwitchChoice.replaceLocalWithCloud),
          child: const Text('Usar só esta conta'),
        ),
      ],
    ),
  );
  return choice ?? AccountSwitchChoice.cancel;
}

/// Tela inicial opcional para conectar a conta Google (Gmail) e ativar o
/// backup automático na nuvem ou continuar usando apenas localmente.
class CloudLoginScreen extends StatelessWidget {
  const CloudLoginScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
    this.cloudSync,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final FirebaseSyncService? cloudSync;

  FirebaseSyncService get _syncService =>
      cloudSync ?? FirebaseSyncService.instance;

  Future<void> _handleSignIn(BuildContext context) async {
    final syncService = _syncService;
    syncService.attachControllers(
      libraryController: libraryController,
      settingsController: settingsController,
    );
    final ok = await syncService.signInWithGoogle(
      onAccountSwitchConfirm: (label) =>
          showAccountSwitchDialog(context, label),
    );
    if (!context.mounted) return;
    if (!ok && syncService.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(syncService.lastError!)),
      );
    }
  }

  Future<void> _confirmContinueWithoutAccount(BuildContext context) async {
    final action = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.cloud_off_rounded,
          color: Theme.of(dialogContext).colorScheme.error,
          size: 32,
        ),
        title: const Text('Continuar sem conta?'),
        content: const Text(
          'Sem conectar sua conta Google, você perde o backup automático na nuvem:\n\n'
          '• Sua retrospectiva anual e livros lidos não ficam protegidos se você trocar ou formatar o aparelho.\n'
          '• Prateleiras, metadados, progresso, marcadores, citações e lista de desejos ficam salvos apenas neste dispositivo.\n\n'
          'Você pode conectar sua conta Google (Gmail) a qualquer momento na aba Ajustes.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Continuar sem conta'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Entrar com Google'),
          ),
        ],
      ),
    );

    if (!context.mounted || action == null) return;
    if (action) {
      await _handleSignIn(context);
    } else {
      await settingsController.setSkippedCloudLogin(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final syncService = _syncService;

    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: syncService,
          builder: (context, _) {
            final theme = Theme.of(context);
            final colorScheme = theme.colorScheme;

            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 28,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'assets/images/app_logo.png',
                            width: 84,
                            height: 84,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              width: 84,
                              height: 84,
                              color: colorScheme.primaryContainer,
                              child: Icon(
                                Icons.menu_book_rounded,
                                size: 42,
                                color: colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'PixelReader',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontFamily: 'serif',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Leitura local com backup automático na nuvem para nunca perder sua biblioteca.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: const <Widget>[
                              _BenefitRow(
                                icon: Icons.cloud_done_outlined,
                                text:
                                    'Backup automático de metadados e progresso de leitura',
                              ),
                              SizedBox(height: 12),
                              _BenefitRow(
                                icon: Icons.auto_awesome_outlined,
                                text:
                                    'Retrospectiva anual e livros lidos sempre protegidos',
                              ),
                              SizedBox(height: 12),
                              _BenefitRow(
                                icon: Icons.bookmarks_outlined,
                                text:
                                    'Prateleiras, marcadores, citações e lista de desejos sincronizados',
                              ),
                              SizedBox(height: 12),
                              _BenefitRow(
                                icon: Icons.smartphone_outlined,
                                text:
                                    'Seus arquivos PDF e EPUB continuam apenas no seu aparelho',
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (syncService.lastError != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          syncService.lastError!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: syncService.isBusy
                            ? null
                            : () => _handleSignIn(context),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        icon: syncService.isBusy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.login_rounded),
                        label: Text(
                          syncService.isBusy
                              ? 'Conectando...'
                              : 'Entrar com Google',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: syncService.isBusy
                            ? null
                            : () => _confirmContinueWithoutAccount(context),
                        child: const Text('Continuar sem entrar'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({
    required this.icon,
    required this.text,
  });

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}
