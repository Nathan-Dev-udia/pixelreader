import 'package:flutter/material.dart';

import '../../../models/reading_annotation.dart';

/// Resultado devolvido ao salvar ou editar uma citação/destaque.
class QuoteEditorResult {
  const QuoteEditorResult({
    required this.quoteText,
    required this.color,
    this.note,
  });

  final String quoteText;
  final HighlightColor color;
  final String? note;
}

/// Modal para escolher cor de marca-texto e nota opcional de uma citação.
class QuoteEditorSheet extends StatefulWidget {
  const QuoteEditorSheet({
    super.key,
    required this.initialQuoteText,
    required this.initialColor,
    this.initialNote,
    this.allowEditingQuote = false,
  });

  static Future<QuoteEditorResult?> show(
    BuildContext context, {
    required String quoteText,
    HighlightColor initialColor = HighlightColor.yellow,
    String? initialNote,
    bool allowEditingQuote = false,
  }) {
    return showModalBottomSheet<QuoteEditorResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => QuoteEditorSheet(
        initialQuoteText: quoteText,
        initialColor: initialColor,
        initialNote: initialNote,
        allowEditingQuote: allowEditingQuote,
      ),
    );
  }

  final String initialQuoteText;
  final HighlightColor initialColor;
  final String? initialNote;
  final bool allowEditingQuote;

  @override
  State<QuoteEditorSheet> createState() => _QuoteEditorSheetState();
}

class _QuoteEditorSheetState extends State<QuoteEditorSheet> {
  late final TextEditingController _quoteController;
  late final TextEditingController _noteController;
  late HighlightColor _selectedColor;

  @override
  void initState() {
    super.initState();
    _quoteController = TextEditingController(text: widget.initialQuoteText);
    _noteController = TextEditingController(text: widget.initialNote ?? '');
    _selectedColor = widget.initialColor;
  }

  @override
  void dispose() {
    _quoteController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _save() {
    final text = _quoteController.text.trim();
    if (text.isEmpty) return;
    final rawNote = _noteController.text.trim();
    Navigator.of(context).pop(
      QuoteEditorResult(
        quoteText: text,
        color: _selectedColor,
        note: rawNote.isEmpty ? null : rawNote,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                widget.allowEditingQuote
                    ? 'Adicionar citação ou nota'
                    : 'Destacar e anotar citação',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFamily: 'serif',
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.allowEditingQuote)
                TextField(
                  controller: _quoteController,
                  minLines: 2,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Trecho ou citação',
                    hintText: 'Digite ou cole um trecho da página...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Color(_selectedColor.colorValue).withValues(
                      alpha: 0.22,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border(
                      left: BorderSide(
                        color: Color(_selectedColor.colorValue),
                        width: 4,
                      ),
                    ),
                  ),
                  child: Text(
                    '"${widget.initialQuoteText}"',
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      height: 1.4,
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Text('Cor do destaque', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Row(
                children: HighlightColor.values.map((colorOption) {
                  final selected = _selectedColor == colorOption;
                  return Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _selectedColor = colorOption),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Color(colorOption.colorValue),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? colorScheme.onSurface
                                : Colors.black26,
                            width: selected ? 2.5 : 1,
                          ),
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check_rounded,
                                size: 20,
                                color: Colors.black87,
                              )
                            : null,
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _noteController,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Nota pessoal (opcional)',
                  hintText: 'Escreva uma reflexão ou comentário...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.bookmark_added_outlined, size: 18),
                    label: const Text('Salvar citação'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
