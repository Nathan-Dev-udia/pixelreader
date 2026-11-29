import 'package:flutter/material.dart';

import '../../../core/services/dictionary_service.dart';

/// Painel modal gratuito de definição de palavras (Wikcionário PT / Free Dictionary EN).
class DictionarySheet extends StatefulWidget {
  const DictionarySheet({
    super.key,
    required this.initialWord,
    DictionaryService? service,
  }) : _service = service;

  static Future<void> show(
    BuildContext context, {
    required String initialWord,
    DictionaryService? service,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => DictionarySheet(
        initialWord: initialWord,
        service: service,
      ),
    );
  }

  final String initialWord;
  final DictionaryService? _service;

  @override
  State<DictionarySheet> createState() => _DictionarySheetState();
}

class _DictionarySheetState extends State<DictionarySheet> {
  late final DictionaryService _service;
  late final TextEditingController _controller;

  DictionaryEntry? _entry;
  String? _error;
  bool _loading = false;
  String _lastQuery = '';

  @override
  void initState() {
    super.initState();
    _service = widget._service ?? DictionaryService();
    final initial = DictionaryService.normalizeLookupWord(widget.initialWord);
    _controller = TextEditingController(text: initial);
    if (initial.isNotEmpty) {
      _lookup(initial);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _lookup(String raw) async {
    final normalized = DictionaryService.normalizeLookupWord(raw);
    if (normalized.isEmpty) {
      setState(() {
        _entry = null;
        _error = null;
        _loading = false;
        _lastQuery = '';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _lastQuery = normalized;
    });

    try {
      final result = await _service.lookup(normalized);
      if (!mounted) return;
      setState(() {
        _entry = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _entry = null;
        _error = '$error'.replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        minChildSize: 0.42,
        maxChildSize: 0.90,
        builder: (context, scrollController) {
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _lookup,
                        decoration: InputDecoration(
                          hintText: 'Pesquisar palavra no dicionário...',
                          isDense: true,
                          prefixIcon: const Icon(Icons.menu_book_outlined),
                          suffixIcon: IconButton(
                            tooltip: 'Buscar',
                            icon: const Icon(Icons.search_rounded),
                            onPressed: () => _lookup(_controller.text),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _buildBody(
                  theme: theme,
                  colorScheme: colorScheme,
                  scrollController: scrollController,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBody({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required ScrollController scrollController,
  }) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Icon(Icons.wifi_off_rounded, size: 42, color: colorScheme.error),
          const SizedBox(height: 10),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          Center(
            child: OutlinedButton.icon(
              onPressed: () => _lookup(_controller.text),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar novamente'),
            ),
          ),
        ],
      );
    }

    if (_lastQuery.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Digite ou selecione uma palavra no texto para consultar o significado.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    if (_entry == null) {
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Icon(
            Icons.search_off_rounded,
            size: 42,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          Text(
            'Nenhuma definição encontrada para "$_lastQuery".',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Tente pesquisar a palavra no singular ou no infinitivo.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    final entry = _entry!;
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Text(
                entry.word,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontFamily: 'serif',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                entry.languageLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
        if (entry.phonetic != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            entry.phonetic!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.primary,
            ),
          ),
        ],
        const SizedBox(height: 14),
        for (final meaning in entry.meanings) ...<Widget>[
          Text(
            meaning.partOfSpeech,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < meaning.definitions.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${i + 1}. ',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      meaning.definitions[i],
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (meaning.example != null)
            Padding(
              padding: const EdgeInsets.only(left: 16, bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border(
                    left: BorderSide(color: colorScheme.primary, width: 3),
                  ),
                ),
                child: Text(
                  '"${meaning.example!}"',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontStyle: FontStyle.italic,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }
}
