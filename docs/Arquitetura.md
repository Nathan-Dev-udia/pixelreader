# Arquitetura — PixelReader

Arquitetura modular organizada por responsabilidade, pensada para inicialização rápida, execução offline-first, baixo consumo de memória e fácil evolução.

## Estrutura de Pastas

```text
android/app/src/main/kotlin/com/example/pixelreader/
├── MainActivity.kt                  # MethodChannel / EventChannel (TTS, teclas de volume e instalador de APK)
└── TtsPlaybackService.kt            # ForegroundService Android + MediaSession + AudioFocus + TTS/MediaPlayer

lib/
├── main.dart                        # Bootstrap do app e inicialização do pdfrx
├── app.dart                         # MaterialApp, temas claro/escuro e tema dinâmico
├── models/
│   ├── book.dart                    # Modelo de livro/documento, formato (PDF/EPUB), fingerprint e estado oculto
│   ├── drive_item.dart              # Modelo preparado para integração futura com Google Drive
│   ├── reader_typography.dart       # Preferências tipográficas, layout e toggle de animação de página
│   ├── reading_annotation.dart      # Modelos HighlightColor, BookBookmark e BookQuote
│   ├── shelf.dart                   # Estantes personalizadas e relação livro-estante
│   └── wishlist_item.dart           # Pastas e itens da Lista de Desejos
├── core/
│   ├── database/
│   │   └── app_database.dart        # SQLite v8 (books, shelves, wishlist, book_bookmarks, book_quotes)
│   ├── services/
│   │   ├── app_update_service.dart      # Checagem de releases no GitHub e download de APK
│   │   ├── book_metadata_service.dart   # Busca online (Apple Books + Google Books + Open Library)
│   │   ├── collection_cover_service.dart# Cache local de capas da lista de desejos e estantes
│   │   ├── cover_service.dart           # Geração lazy de capas com fila sequencial e cache JPEG
│   │   ├── dictionary_service.dart      # Lookup gratuito (Wikcionário PT + Free Dictionary API EN)
│   │   ├── edge_tts_client.dart         # Cliente WebSocket Microsoft Edge Neural (Sec-MS-GEC v2)
│   │   ├── epub_parser.dart             # Parser leve de EPUB em Isolate (capítulos, imagens embutidas, sumário e capa)
│   │   ├── file_fingerprint.dart        # Assinatura SHA-256 parcial para rastrear arquivos movidos
│   │   ├── folder_picker_service.dart   # Seletor de pastas (SAF -> caminho local)
│   │   ├── google_drive_service.dart    # Cliente Drive REST API / appDataFolder (preparado para etapa futura)
│   │   ├── permission_service.dart      # Permissões de armazenamento Android
│   │   ├── piper_voice_manager.dart     # Gerenciador/síntese Piper Neural offline via sherpa_onnx
│   │   ├── quotes_export_service.dart   # Formatação/agrupamento de citações para Texto e Markdown
│   │   ├── settings_service.dart        # Persistência via SharedPreferences
│   │   ├── storage_scanner.dart         # Varredura de pastas (.pdf e .epub) em Isolate (compute)
│   │   ├── translation_service.dart     # Tradutor gratuito online (Google Translate + MyMemory fallback)
│   │   ├── tts_service.dart             # Bridge Flutter <-> TtsPlaybackService + síntese Edge/Piper
│   │   ├── tts_text_chunker.dart        # Segmentação de parágrafos em trechos faláveis
│   │   └── volume_key_service.dart      # Interceptação opcional dos botões físicos de volume para virar páginas
│   └── theme/
│       ├── app_theme.dart               # Temas Sistema/Dia/Papel/Escuro, chipTheme sem checkmark e ReadingTheme
│       └── paper_texture_overlay.dart   # Textura sutil de papel na interface
├── controllers/
│   ├── library_controller.dart          # Estado do acervo, busca, filtro por favoritos/gênero, ordenação e estantes
│   └── settings_controller.dart         # Estado de pastas monitoradas, tipografia, temas e voz/ritmo TTS
└── features/
    ├── home/
    │   ├── home_shell.dart              # Navegação inferior (Lendo Agora, Biblioteca, Quero ler, Ajustes) e sync TTS contínuo
    │   └── reading_now_screen.dart      # Visão dedicada aos livros em leitura ativa
    ├── library/
    │   ├── book_details_screen.dart     # Sinopse limpa, metadados online, capas, marcadores, citações e ações de arquivo
    │   ├── library_screen.dart          # Abas Livros, Prateleiras e Citações; busca, filtro por gênero e 3 layouts
    │   ├── quotes_tab_content.dart      # Aba global de citações com busca, filtros por livro/cor e exportação .md/.txt
    │   └── widgets/
    │       └── book_cover.dart          # Capa sob demanda com cacheWidth reduzido e fallback tipográfico
    ├── shelves/
    │   └── shelves_screen.dart          # Estantes personalizadas
    ├── wishlist/
    │   └── wishlist_screen.dart         # Lista de desejos com pastas e capas
    ├── folders/
    │   └── folders_screen.dart          # Pastas monitoradas e toggle "Ler todos os documentos"
    ├── drive/
    │   └── drive_tab_content.dart       # UI preparada para etapa futura de Google Drive (atualmente oculta)
    ├── reader/
    │   ├── epub_paginator.dart          # Paginação horizontal segura por tela (incluindo blocos de imagem) para EPUB
    │   ├── epub_reader_screen.dart      # Leitor paginado EPUB (deslize 3D opcional, seleção, TTS, busca)
    │   ├── jump_history.dart            # Pilha de histórico de saltos entre páginas/capítulos
    │   ├── pdf_reflow_formatter.dart    # Reflow para PDF com decomposição de ligaduras e des-hifenização
    │   ├── reader_screen.dart           # Leitor PDF (Modo Documento padrão + Modo Leitura Reflow opcional)
    │   └── widgets/
    │       ├── dictionary_sheet.dart            # Modal de consulta ao dicionário
    │       ├── quote_editor_sheet.dart          # Editor de cor de destaque e nota pessoal da citação
    │       ├── reader_annotations_sheet.dart    # Painel de marcadores/citações, Region selecionável e spans grifados
    │       ├── reader_appearance_sheet.dart     # Painel Aa (7 fontes offline, layout e toggle Animação de página)
    │       ├── reader_orientation_sheet.dart    # Seletor de orientação explícita
    │       ├── reader_outline_sheet.dart        # Modal de sumário hierárquico
    │       ├── reader_page_turn_transition.dart # Transição 3D de folha virando para EPUB e PDF Reflow
    │       ├── reader_search_bar.dart           # Barra de busca e lista de ocorrências
    │       ├── reader_thumbnails_sheet.dart     # Grade de miniaturas de páginas
    │       ├── reader_tts_bar.dart              # Miniplayer TTS e seletor de vozes organizado por idioma/motor
    │       └── translation_sheet.dart           # Modal de tradução de trechos com seletor de idioma destino
    ├── settings/
    │   └── settings_screen.dart         # Temas, cache, gerenciamento de reset e checagem de atualizações
    └── update/
        └── app_update_dialog.dart       # Diálogo de nova versão, limpeza de release notes e download do APK
```

## Decisões Técnicas e Otimizações

1. **Abertura instantânea e preservação ao mover arquivos:** O catálogo reside no SQLite (`pixelreader.db`). `AppDatabase.syncScannedFiles` executa o diff transacional em lote e reconecta livros movidos de pasta usando o `file_fingerprint` (SHA-256 parcial do cabeçalho, trecho central, final e tamanho), mantendo página atual, favorito, marcadores e citações.
2. **Escopo controlado de leitura:** Por padrão o app lê apenas as pastas escolhidas pelo usuário, mantendo a opção explícita **"Ler todos os documentos"** quando desejado.
3. **Processamento pesado fora da UI:** `StorageScanner`, `EpubParser`, decodificação/compressão JPEG em `CoverService` e inferência offline `sherpa_onnx` (`PiperVoiceManager`) utilizam `Isolate`/`compute`, evitando engasgos de scroll ou animações.
4. **Capas sob demanda com fila:** `CoverService` gera miniaturas reduzidas (`240px`) em fila sequencial, pausa automaticamente enquanto o leitor está em uso e salva em `ApplicationSupportDirectory/covers/`.
5. **Gestos vs. seleção de texto no EPUB:** `ReaderSelectableRegion` encapsula `SelectionArea` fora do `PageView.builder` com rastreamento leve em `Listener` (`onShortTapUp`), garantindo que o deslize horizontal para virar página não seja sequestrado por recognizers internos do `SelectableRegion`, mantendo o toque longo para selecionar texto, grifar ou consultar o dicionário.
6. **TTS multi-motor em segundo plano:** `TtsPlaybackService.kt` gerencia `ForegroundService`, `MediaSessionCompat` e foco de áudio no Android. Vozes do sistema usam `android.speech.tts.TextToSpeech` diretamente no serviço; vozes Microsoft Edge Neural e Piper Neural são sintetizadas sob demanda (com prefetch do próximo trecho) e reproduzidas via `MediaPlayer`. Enquanto o usuário ouve fora da tela do leitor, `HomeShell` persiste continuamente o progresso da página no banco local.
7. **Estabilidade de paginação e imagens no modo leitura:** `EpubParser` preserva blocos de imagens embutidas e `EpubPaginator` mantém capítulos e imagens paginados com transição 3D física (`ReaderPageTurnTransition`), bloqueando as margens seguras (`MediaQuery.viewPadding`) no EPUB para que abrir/ocultar o menu não desloque a diagramação da página.
