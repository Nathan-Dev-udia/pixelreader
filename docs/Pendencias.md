# Pendências — PixelReader

Lista de tarefas e funcionalidades planejadas para a evolução do **PixelReader**. Conforme cada item for concluído, ele é marcado aqui e documentado em [Funcionalidades.md](Funcionalidades.md).

## Infraestrutura e Distribuição

- [x] Configurar build do APK de release assinado no GitHub Actions (`arm64`) e publicação automática na aba Releases.
- [x] Implementar verificação de atualização no app via GitHub Releases com instalador interno (`AppUpdateService` / `AppUpdateDialog`).
- [ ] **Publicação na Google Play Store (em andamento):** preparação técnica concluída — `applicationId` definido para `com.ondapixel.pixelreader`, acesso a arquivos migrado para SAF (`MANAGE_EXTERNAL_STORAGE` removido), flavors `play`/`github` configurados (`REQUEST_INSTALL_PACKAGES` e auto-atualizador isolados no flavor `github`), upload automático via GitHub Actions (`.github/workflows/build-play-aab.yml` → faixa `internal`) **validado** (a atualização **1.0.4+4** apareceu corretamente na Play Store no Teste Interno), páginas legais publicadas no GitHub Pages em `https://nathan-dev-udia.github.io/ondapixel-legal/` (repositório `Nathan-Dev-udia/ondapixel-legal`, clone local em `/home/nathan/Projetos/html e css/ondapixel-legal`) e **todas as declarações de Conteúdo do app concluídas** (Política de Privacidade, Classificação IARC, Público-alvo 13+, Segurança dos dados, ID de publicidade, Saúde, Serviços financeiros, Governo e `FOREGROUND_SERVICE_MEDIA_PLAYBACK` com vídeo demonstrativo). Pendentes: concluir página **Detalhes do app** (categoria, contato, banner e capturas de tela) e teste fechado no Play Console; e investigar o aviso *"Este app só está disponível para seus outros dispositivos"* no **Motorola Edge 60 Fusion** durante o Teste Interno.
- [x] Implementar aviso nativo de nova versão no flavor `play` usando a API oficial **Google Play In-App Updates** (sem baixar APK externo, mantendo conformidade com as políticas do Google Play).
- [x] Animação de abertura de 3 segundos da logo (`AnimatedLogoSplash`): livro se abrindo com aura de luz e pixels mágicos na paleta da logo, com transição suave para o app (respeitando "Reduzir animações").
- [ ] Criar skills do projeto no Antigravity (`.agents/skills/<nome>/SKILL.md`) para automatizar fluxos recorrentes.

## Base do Projeto e Persistência Local

- [x] Definir tema, tipografia e interface minimalista com modos **Sistema**, **Dia**, **Papel** e **Escuro**.
- [x] Estruturar arquitetura do app e persistência local (biblioteca, progresso, favoritos, estantes, desejos e cache de capas) 100% offline.
- [x] Expandir persistência local para marcadores (`book_bookmarks`) e citações/destaques com notas (`book_quotes`).
- [ ] Persistir histórico de palavras consultadas no dicionário.
- [ ] Exportar e importar backup do banco de dados (biblioteca, progresso, citações, marcadores e prateleiras) para migração entre dispositivos.

## Biblioteca e Gerenciamento de Arquivos

- [x] Permitir escolher pastas específicas do dispositivo para leitura (evitando varredura global lenta por padrão) + opção **"Ler todos os documentos"**.
- [x] Usar capa nativa do PDF (página 1) e EPUB por padrão, com opção de buscar metadados (Apple Books, Open Library, Google Books e busca por ISBN detectado no PDF) e capas alternativas online ou da galeria.
- [x] Editor manual completo de metadados (título, autor/editora, série/sistema, número do volume, gênero com atalho RPG, ano e sinopse) com seleção de capa personalizada da galeria.
- [x] Modos de visualização da biblioteca: completa, resumida e grade, com troca instantânea entre abas (**Livros**, **Prateleiras**, **Citações**) e filtros por favoritos, **lidos**, **gênero** e **série**.
- [x] Classificação automática como **Lido** ao atingir >=98% da leitura, botão manual **"Marcar como lido"** e gravação da data de conclusão (`finished_at`) para a futura Retrospectiva.
- [x] Cache offline das capas e sinopses na Lista de Desejos.
- [x] Busca complementar de ISBN brasileiro via **BrasilAPI (CBL)** para livros nacionais e de RPG.
- [x] Prateleiras em grade com modo de organização (ícone de lápis com balanço intermitente, reordenação ao segurar e arrastar e confirmação antes de remover).
- [x] Gerenciamento de acervo: ocultar/restaurar livro da biblioteca, excluir arquivo do aparelho, resetar biblioteca e conservar progresso/citações/marcadores ao mover arquivos de pasta (`file_fingerprint`).
- [ ] Validar em testes práticos (inclusive com livros/PDFs de RPG) a busca por Google Books + BrasilAPI (CBL) + detecção automática de ISBN e o editor manual de metadados/capa da galeria.
- [ ] Tela de **Retrospectiva** mensal/anual (estatísticas visuais de livros lidos, gêneros, autores e séries concluídas usando `is_read` e `finished_at`).
- [ ] Adicionar modo de visualização focado apenas em miniaturas grandes de capas (sem título/rodapé).

## Formatos Suportados

- [x] Suporte completo a **PDF** (Modo Documento + Modo Leitura Reflow opcional com exibição de imagens).
- [x] Suporte completo a **EPUB** (leitura paginada, imagens embutidas, sumário, busca, capa e anotações).
- [ ] Suporte a **MOBI, AZW3, FB2, DOC, DOCX, RTF, TXT, CHM e DjVu**.

## Experiência de Leitura e Navegação

- [x] Temas de leitura: Dia, Noite, Sépia e Console.
- [x] Controle tipográfico (EPUB e PDF Reflow): fonte, tamanho, espaçamento entre linhas e parágrafos, margens, alinhamento (justificado ou à esquerda) e **animação 3D de virada de página**.
- [x] Miniaturas de páginas, sumário hierárquico, busca interna com contexto e histórico de saltos.
- [x] Orientação explícita por sessão (Rotação livre, Retrato, Paisagem Esq/Dir).
- [x] Virada de páginas pelos botões físicos de volume quando os menus do leitor estiverem fechados.
- [ ] Ajuste fino de brilho deslizando o dedo na borda da tela.
- [ ] Hifenização automática no leitor fluido.
- [ ] Fontes personalizadas ("Minhas fontes"): importar e instalar arquivos `.ttf`/`.otf` próprios.
- [ ] Melhorar a tela inicial com efeitos sutis de neve ou partículas (com opção de ativar/desativar nos Ajustes e respeitando a opção "Reduzir animações" do sistema).

## Recursos Avançados de Documentos

- [x] Modo de coluna única (reflow) opcional para PDFs de texto corrido, com decomposição de ligaduras (`ﬁ`, `ﬂ`, `ﬀ`, etc.) e suporte a páginas com imagens.
- [ ] Recorte automático de margens em branco no modo retrato (recorte lateral automático no PDF em modo paisagem já implementado; falta expandir para retrato e DjVu).
- [ ] Notas de rodapé em pop-up flutuante (EPUB, FB2 e DOCX).
- [ ] Modo multijanela (tela dividida para comparar dois livros ou livro + tradução) e divisão de documentos.

## Grifos, Anotações, Tradução e Dicionário

- [x] Destaques no texto com 4 cores configuráveis, notas pessoais e marcadores por livro.
- [x] Dicionário gratuito integrado na seleção de texto e menu do leitor (Wikcionário PT + Free Dictionary EN).
- [x] Tradutor gratuito integrado na seleção de texto e menu do leitor (`TranslationService`).
- [x] Exportação de citações e notas como texto simples ou Markdown.
- [x] Seção unificada global reunindo citações e notas de **todos os livros** (aba **Citações** na Biblioteca).
- [ ] Seção dedicada de histórico de palavras pesquisadas no dicionário.
- [ ] Integração opcional com biblioteca de dicionários offline instalados no Android (ColorDict, GoldenDict, Livio) e atalho para tradução completa de livros.

## Áudio (TTS) e Sincronização em Nuvem

- [x] Leitura em voz alta em segundo plano (`TtsPlaybackService`) com tela bloqueada, notificação de mídia, salvamento contínuo da página e suporte multi-motor organizado por idioma (Microsoft Edge Neural Online, Piper Neural Offline via `sherpa_onnx` e vozes nativas do Android).
- [x] Sincronização local-first na nuvem com Firebase Auth (Google Sign-In) + Cloud Firestore (`FirebaseSyncService`), preservando metadados, progresso, status lido (`finished_at`), prateleiras, marcadores, citações, lista de desejos, exclusões (tombstones) e configurações.
- [ ] Opção de salvar e sincronizar na nuvem as fotos de capa personalizadas (de livros e prateleiras — revisar como foi implementado no projeto **Pixel Planner**).
- [ ] Aprimorar o salvamento e a restauração dos livros vinculados dentro das prateleiras na nuvem (preservando a ordem personalizada e garantindo a reconexão automática quando os arquivos forem escaneados novamente ou em outro aparelho).
- [ ] Configurar OAuth Android / Google Cloud e reativar aba **Drive** (atualmente oculta em `HomeShell`, com estrutura base em `google_drive_service.dart` e `drive_tab_content.dart`) para listar pastas/arquivos do Google Drive e abrir documentos sem baixar definitivamente.
- [ ] Sincronização via Google Drive (`appDataFolder`) para manter progresso de leitura, marcadores, citações e notas entre dispositivos.
