import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Modos explícitos de orientação de tela no leitor.
enum ReaderOrientation {
  auto(
    label: 'Rotação livre',
    subtitle: 'Segue a rotação automática do aparelho',
    icon: Icons.screen_rotation_rounded,
  ),
  portrait(
    label: 'Retrato',
    subtitle: 'Mantém a tela em pé',
    icon: Icons.stay_current_portrait_rounded,
  ),
  landscapeLeft(
    label: 'Paisagem (Esquerda)',
    subtitle: 'Deita a página para o lado esquerdo',
    icon: Icons.stay_current_landscape_rounded,
  ),
  landscapeRight(
    label: 'Paisagem (Direita)',
    subtitle: 'Deita a página para o lado direito',
    icon: Icons.screen_lock_landscape_rounded,
  );

  const ReaderOrientation({
    required this.label,
    required this.subtitle,
    required this.icon,
  });

  final String label;
  final String subtitle;
  final IconData icon;

  bool get isLandscape =>
      this == ReaderOrientation.landscapeLeft ||
      this == ReaderOrientation.landscapeRight;

  List<DeviceOrientation> get deviceOrientations {
    switch (this) {
      case ReaderOrientation.auto:
        return const <DeviceOrientation>[];
      case ReaderOrientation.portrait:
        return const <DeviceOrientation>[DeviceOrientation.portraitUp];
      case ReaderOrientation.landscapeLeft:
        return const <DeviceOrientation>[DeviceOrientation.landscapeLeft];
      case ReaderOrientation.landscapeRight:
        return const <DeviceOrientation>[DeviceOrientation.landscapeRight];
    }
  }

  Future<void> apply() {
    return SystemChrome.setPreferredOrientations(deviceOrientations);
  }
}

/// Seletor modal para escolher rotação livre, retrato ou paisagem esquerda/direita.
class ReaderOrientationSheet extends StatelessWidget {
  const ReaderOrientationSheet({
    super.key,
    required this.current,
  });

  final ReaderOrientation current;

  static Future<ReaderOrientation?> show(
    BuildContext context, {
    required ReaderOrientation current,
  }) {
    return showModalBottomSheet<ReaderOrientation>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ReaderOrientationSheet(current: current),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Row(
                  children: <Widget>[
                    Text('Orientação da tela', style: theme.textTheme.titleLarge),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: ReaderOrientation.values.map((option) {
                      final selected = option == current;
                      return ListTile(
                        leading: Icon(
                          option.icon,
                          color: selected ? colorScheme.primary : null,
                        ),
                        title: Text(
                          option.label,
                          style: TextStyle(
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? colorScheme.primary : null,
                          ),
                        ),
                        subtitle: Text(option.subtitle),
                        trailing: selected
                            ? Icon(
                                Icons.check_rounded,
                                color: colorScheme.primary,
                              )
                            : null,
                        onTap: () => Navigator.of(context).pop(option),
                      );
                    }).toList(growable: false),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
