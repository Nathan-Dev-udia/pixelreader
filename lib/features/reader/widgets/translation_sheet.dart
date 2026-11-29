import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/translation_service.dart';

/// Painel modal para traduzir trechos selecionados ou frases digitadas livremente.
class TranslationSheet extends StatefulWidget {
  const TranslationSheet({
    super.key,
    required this.initialText,
    required this.initialTargetLang,
  });

  final String initialText;
  final String initialTargetLang;

  static Future<void> show(
    BuildContext context, {
    String initialText = '',
    String initialTargetLang = 'pt',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => TranslationSheet(
        initialText: initialText,
        initialTargetLang: initialTargetLang,
      ),
    );
  }

  @override
  State<TranslationSheet> createState() => _TranslationSheetState();
}

class _TranslationSheetState extends State<TranslationSheet> {
  final TranslationService _service = TranslationService();
  late final TextEditingController _inputController;

  late String _targetLang;
  TranslationResult? _result;
  String? _errorMessage;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _inputController = TextEditingController(text: widget.initialText.trim());
    _targetLang = widget.initialTargetLang;
    if (_inputController.text.isNotEmpty) {
      _runTranslate();
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _runTranslate() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _result = null;
        _errorMessage = null;
        _loading = false;
      });
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final translated = await _service.translate(
        text,
        targetLang: _targetLang,
      );
      if (!mounted) return;
      setState(() {
        _result = translated;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = '$error'.contains('SocketException')
            ? 'Sem conexão com a internet para traduzir este trecho.'
            : '$error'.replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + viewInsets),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.translate_rounded, color: colorScheme.primary),
                const SizedBox(width: 10),
                Text(
                  'Tradutor',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: 'serif',
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (_result?.detectedSourceLang != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${_result!.detectedSourceLang!.toUpperCase()} → ${_targetLang.toUpperCase()}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _inputController,
              minLines: 2,
              maxLines: 5,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _runTranslate(),
              decoration: InputDecoration(
                labelText: 'Trecho ou palavra',
                hintText: 'Digite ou cole um trecho para traduzir',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixIcon: IconButton(
                  tooltip: 'Traduzir',
                  onPressed: _loading ? null : _runTranslate,
                  icon: const Icon(Icons.send_rounded),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: TranslationLanguage.values.map((lang) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(lang.label),
                      selected: _targetLang == lang.code,
                      onSelected: (_) {
                        setState(() => _targetLang = lang.code);
                        _runTranslate();
                      },
                    ),
                  );
                }).toList(growable: false),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              constraints: const BoxConstraints(minHeight: 90, maxHeight: 240),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colorScheme.outline.withValues(alpha: 0.45),
                ),
              ),
              child: _loading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    )
                  : _errorMessage != null
                      ? Text(
                          _errorMessage!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.error,
                          ),
                        )
                      : _result == null
                          ? Text(
                              'Toque em enviar ou escolha um idioma para traduzir.',
                              style: theme.textTheme.bodySmall,
                            )
                          : SingleChildScrollView(
                              child: SelectableText(
                                _result!.translatedText,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  height: 1.48,
                                ),
                              ),
                            ),
            ),
            if (_result != null && !_loading) ...<Widget>[
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Text(
                    'Fonte: ${_result!.provider}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: _result!.translatedText),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            duration: Duration(milliseconds: 1500),
                            content: Text('Tradução copiada.'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Copiar tradução'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
