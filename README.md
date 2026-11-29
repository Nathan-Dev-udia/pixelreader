# PixelReader

Leitor de livros e documentos (**PDF** e **EPUB**) desenvolvido em **Flutter** para **Android**, focado em leitura confortável no estilo papel digital, funcionamento offline-first, áudio em segundo plano e organização completa da biblioteca pessoal.

## Visão Geral

- **Plataforma:** Android (`arm64-v8a` / `armeabi-v7a`).
- **Proposta:** Unir uma interface limpa e silenciosa (com temas **Sistema**, **Dia**, **Papel** e **Escuro**) a recursos avançados de leitura e gerenciamento local sem depender de serviços pagos.
- **Privacidade e Offline-first:** Catálogo, capas, progresso, marcadores e citações ficam armazenados localmente em SQLite (`pixelreader.db`). Recursos de rede (metadados/capas alternativas, dicionário, tradução online, vozes neurais da Microsoft Edge e verificação de atualização) são opcionais ou acionados sob demanda.

## Principais Funcionalidades

### Biblioteca e Organização
- **Pastas monitoradas sob controle:** escolha diretórios específicos para evitar varredura lenta no armazenamento inteiro, ou ative **"Ler todos os documentos"** quando quiser.
- **Lendo Agora, Estantes, Lista de Desejos e Citações:** acompanhamento contínuo das leituras em andamento, organização em estantes personalizadas, lista de desejos e aba global **Citações** na Biblioteca para consultar, filtrar e exportar seus destaques.
- **Filtros por Favoritos e Gênero:** barra horizontal com favoritos (estrela) e detecção automática dos gêneros presentes no acervo, além dos modos **Grade**, **Resumida** e **Completa**.
- **Gerenciamento completo de acervo:** ocultar/restaurar livros da biblioteca sem apagar do aparelho, excluir o arquivo físico quando desejado e resetar a lista mantendo histórico, progresso, citações e marcadores ao mover arquivos de pasta (rastreamento por `file_fingerprint` SHA-256).
- **Metadados e capas:** extração local da capa (página 1 do PDF ou capa embutida do EPUB) com cache JPEG, além de busca online gratuita (Apple Books, Google Books e Open Library) para sinopse, autor, ano, avaliação e capas alternativas.

### Leitor de PDF e EPUB
- **PDF versátil:** **Modo Documento** (renderização via `pdfrx` com zoom, sumário hierárquico, miniaturas de páginas, busca com destaque e histórico de saltos) + **Modo Leitura (Reflow)** para leitura contínua em coluna única com exibição de imagens e normalização de ligaduras tipográficas (`ﬁ`, `ﬂ`, `ﬀ`, `ﬃ`, `ﬄ`, `ﬅ`, `ﬆ`).
- **EPUB paginado:** parser leve em `Isolate` separado com suporte a imagens embutidas, paginação horizontal, sumário de capítulos, busca textual em todo o livro e layout travado para não variar ao abrir/ocultar menus.
- **Painel `Aa` compartilhado (EPUB e PDF Reflow):** 7 famílias tipográficas offline (`Serifa`, `Literária`, `Clássica`, `Slab`, `Sem Serifa`, `Lato`, `Mono`), tamanho de fonte, espaçamento entre linhas e parágrafos, margens, alinhamento (justificado ou à esquerda), temas (**Dia**, **Sépia**, **Noite**, **Console**) e toggle **Animação de página** (efeito 3D físico com dobra da página).
- **Controles práticos:** orientação explícita por sessão (livre, retrato ou paisagem) e virada de páginas pelos **botões físicos de volume** quando os menus estiverem fechados.

### Marcadores, Citações, Tradução e Dicionário
- **Marcadores:** marque páginas (PDF) ou capítulos (EPUB) pelo leitor ou pelos detalhes do livro.
- **Destaques, Citações e Exportação:** selecione trechos no Modo Leitura (PDF) ou no EPUB para destacar com 4 cores e salvar notas pessoais; visualize tudo em **Biblioteca → Citações** e exporte em **Texto (.txt)** ou **Markdown (.md)**.
- **Dicionário e Tradutor gratuitos integrados:** toque longo + **Significado** (Wikcionário PT / Free Dictionary EN) ou **Traduzir** (`TranslationService`), também acessíveis pelo menu **`⋮`**.

### Leitura em Voz Alta (TTS Multi-Motor em Segundo Plano)
- **Execução contínua:** serviço nativo Android em primeiro plano (`TtsPlaybackService`) com controles na notificação de mídia, lock screen, salvamento contínuo da página em segundo plano e salto automático de páginas somente com imagem.
- **Três motores organizados por idioma:**
  - **Microsoft Edge Neural Online:** vozes naturais gratuitas (requer internet).
  - **Piper Neural Offline (`sherpa_onnx`):** modelos baixáveis no aparelho ou importados via arquivo `.tar.bz2` (100% offline).
  - **Vozes nativas do sistema Android:** offline ou de rede já configuradas no aparelho.

### Distribuição e Atualização no App
- **CI/CD no GitHub Actions:** cada push na branch `main` gera e publica APK assinado na aba Releases (`.github/workflows/release-apk.yml`).
- **Atualizador interno:** `AppUpdateService` e `AppUpdateDialog` verificam novas versões no GitHub Releases e iniciam a instalação do APK dentro do app.

## Arquitetura e Estrutura do Projeto

O projeto adota uma arquitetura modular dividida por camadas e responsabilidades:

```text
pixelreader/
├── android/app/src/main/kotlin/com/example/pixelreader/
│   ├── MainActivity.kt              # MethodChannel / EventChannel (TTS, teclas de volume e instalador de APK)
│   └── TtsPlaybackService.kt        # ForegroundService + MediaSession + TextToSpeech / MediaPlayer
├── lib/
│   ├── main.dart                    # Bootstrap do app e inicialização do motor PDF (pdfrx)
│   ├── app.dart                     # MaterialApp, temas dinâmicos e inicialização de serviços
│   ├── models/                      # Modelos imutáveis (Book, Shelf, WishlistItem, ReadingAnnotation, ReaderTypographySettings, DriveItem)
│   ├── controllers/                 # ChangeNotifiers de estado global (LibraryController, SettingsController)
│   ├── core/
│   │   ├── database/                # SQLite (app_database.dart v8: livros, estantes, desejos, marcadores e citações)
│   │   ├── services/                # Varredura em Isolate, capas, EPUB parser, metadados, dicionário, tradutor, exportação de citações, TTS, volume e updater
│   │   └── theme/                   # Paletas Sistema/Dia/Papel/Escuro, ReadingTheme e textura sutil de papel
│   └── features/                    # Telas e widgets por domínio (home, library + citações, shelves, wishlist, folders, reader, settings, update)
└── docs/                            # Documentação viva de arquitetura, funcionalidades, pendências e novidades de release
```

- **Camada de UI (`features/`) e Estado (`controllers/`):** telas reagem a `LibraryController` e `SettingsController` via `AnimatedBuilder`/`ListenableBuilder`.
- **Camada de Dados (`core/database/` e `core/services/`):** operações pesadas (varredura de diretórios, parsing de EPUB, compressão JPEG de capas e síntese neural Piper via `sherpa_onnx`) rodam fora da thread principal (`compute` / `Isolate`), mantendo o scroll e a navegação fluidos.
- **Ponte Nativa Android (`MainActivity.kt` + `TtsPlaybackService.kt`):** controla reprodução em segundo plano com foco de áudio, *wake lock* e notificação de mídia, recebendo áudio pré-sintetizado do Dart quando usando motores Edge ou Piper.

> Detalhes completos da árvore de arquivos e decisões técnicas estão em [`docs/Arquitetura.md`](docs/Arquitetura.md).

## Tecnologias Principais

- **Flutter & Dart** (`sdk: ^3.10.7`)
- **`pdfrx`** para renderização, busca, sumário e extração de texto em PDF
- **`sqflite`** + **`shared_preferences`** para persistência local
- **`sherpa_onnx`** para síntese neural Piper offline
- **`archive` & `xml`** para parsing de EPUB
- **`http`**, **`file_picker`**, **`permission_handler`**, **`image`**, **`package_info_plus`**

## Como Executar e Testar

Pré-requisitos: Flutter SDK instalado (`^3.10.7`) e dispositivo ou emulador Android conectado.

```bash
# Instalar dependências
flutter pub get

# Análise estática e testes unitários/de widget
flutter analyze
flutter test

# Executar em modo debug no aparelho/emulador
flutter run

# Gerar APK de debug ou release
flutter build apk --debug
flutter build apk --release
```

## Documentação Adicional

- [Arquitetura detalhada (`docs/Arquitetura.md`)](docs/Arquitetura.md)
- [Funcionalidades entregues (`docs/Funcionalidades.md`)](docs/Funcionalidades.md)
- [Lista de pendências e próximos passos (`docs/Pendencias.md`)](docs/Pendencias.md)
