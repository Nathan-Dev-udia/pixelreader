# Arquitetura — PixelReader

Arquitetura enxuta organizada por responsabilidade, pensada para inicialização rápida, consumo baixo de memória e facilidade de evolução.

## Estrutura de Pastas (`lib/`)

```text
lib/
├── main.dart                          # Bootstrap do app e inicialização do motor PDF (pdfrx)
├── app.dart                           # MaterialApp, temas claro/escuro e tema dinâmico
├── models/
│   ├── book.dart                      # Modelo imutável de livro/documento, formato (PDF/EPUB) e progresso
│   └── reader_typography.dart         # Configurações tipográficas do modo livro/reflow
├── core/
│   ├── database/
│   │   └── app_database.dart          # SQLite local (tabela books, índices e sync em batch)
│   ├── services/
│   │   ├── book_metadata_service.dart # Busca metadados e capas alternativas (Google Books + Open Library)
│   │   ├── cover_service.dart         # Geração lazy de capas (PDF pág. 1 / capa EPUB) com fila e cache JPEG
│   │   ├── epub_parser.dart           # Parser leve de EPUB em Isolate (capítulos, sumário e capa)
│   │   ├── folder_picker_service.dart # Seleção de diretórios e conversão de URI SAF para caminho local
│   │   ├── permission_service.dart    # Permissões de armazenamento Android
│   │   ├── settings_service.dart      # Persistência de preferências via SharedPreferences
│   │   └── storage_scanner.dart       # Varredura de pastas (.pdf e .epub) em Isolate separado (compute)
│   └── theme/
│       └── app_theme.dart             # Paleta estilo Kindle (papel/escuro) e ReadingTheme (Dia/Sépia/Noite/Console)
├── controllers/
│   ├── library_controller.dart        # Estado da biblioteca, filtros, ordenação e progresso
│   └── settings_controller.dart       # Estado das pastas monitoradas, visualização e temas
└── features/
    ├── home/
    │   └── home_shell.dart            # Navegação principal em 3 abas (Biblioteca, Pastas, Ajustes)
    ├── library/
    │   ├── book_details_screen.dart   # Detalhes do livro, sinopse, busca de metadados e capas alternativas
    │   ├── library_screen.dart        # Estante de livros, busca, "Continuar lendo", menu rápido e 3 layouts
    │   └── widgets/
    │       └── book_cover.dart        # Widget de capa com carregamento sob demanda e fallback estilizado
    ├── folders/
    │   └── folders_screen.dart        # Seleção de pastas específicas e toggle "Ler todos os documentos"
    ├── reader/
    │   ├── epub_paginator.dart        # Paginação horizontal por tela para capítulos EPUB
    │   ├── epub_reader_screen.dart    # Leitor paginado estilo Kindle para EPUB (deslize lateral, busca, Aa)
    │   ├── jump_history.dart          # Pilha de histórico de saltos entre páginas/capítulos
    │   ├── pdf_reflow_formatter.dart  # Formatador de texto extraído para Modo Leitura (Reflow) em PDF
    │   ├── reader_screen.dart         # Leitor PDF (Modo Documento padrão + Modo Leitura Reflow opcional)
    │   └── widgets/
    │       ├── reader_appearance_sheet.dart   # Painel Aa (7 fontes offline, espaçamento, margens, alinhamento)
    │       ├── reader_orientation_sheet.dart  # Seletor de orientação (Livre, Retrato, Paisagem Esq/Dir)
    │       ├── reader_outline_sheet.dart      # Modal de sumário (PdfOutlineNode)
    │       ├── reader_search_bar.dart        # Barra de busca e lista de ocorrências (PdfTextSearcher)
    │       └── reader_thumbnails_sheet.dart  # Grade de miniaturas de páginas (PdfPageView)
    └── settings/
        └── settings_screen.dart       # Preferências visuais e limpeza de cache
```

## Decisões de Otimização

1. **Abertura instantânea da biblioteca:** Os dados catalogados ficam no SQLite (`pixelreader.db`). Ao abrir o app, a lista aparece imediatamente a partir do banco enquanto a sincronização de pastas roda de forma assíncrona.
2. **Escopo controlado de leitura:** Por padrão o app lê apenas as pastas escolhidas pelo usuário (evitando varreduras lentas em todo o armazenamento como ocorre em outros leitores), mantendo a opção explícita **"Ler todos os documentos"** quando desejado.
3. **Varredura fora da thread principal:** `StorageScanner` usa `compute()` para percorrer diretórios em um `Isolate` dedicado sem travar animações ou gestos.
4. **Capas geradas sob demanda e com fila:** `CoverService` renderiza a página 1 em largura reduzida (`240px`) apenas quando o item entra na tela, com **fila sequencial (1 job por vez)**, codificação JPEG em `Isolate` (`compute`) sem readback de GPU, pausa automática enquanto o leitor está aberto, deduplicação de requisições e salvamento em `ApplicationSupportDirectory/covers/`. Na UI, `Image.file(..., cacheWidth: 240)` reduz o uso de RAM de bitmaps decodificados.
5. **Sync transacional em lote:** `AppDatabase.syncScannedFiles` executa inserções, atualizações e remoções dentro de uma única transação SQLite (`Batch`), preservando página atual, total de páginas, capa e favorito de arquivos já conhecidos.
