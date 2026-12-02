# Funcionalidades Implementadas — PixelReader

Registro vivo do que o aplicativo já entrega até o momento.

## Base do Projeto, Arquitetura e CI/CD

- [x] Projeto Flutter estruturado para Android (`pixelreader`).
- [x] Documentação viva em `docs/` ([Arquitetura.md](Arquitetura.md), [Pendencias.md](Pendencias.md), [Funcionalidades.md](Funcionalidades.md)).
- [x] Arquitetura modular (`models`, `core/database`, `core/services`, `core/theme`, `controllers`, `features`) com ponte nativa Android (`MainActivity.kt` e `TtsPlaybackService.kt`).
- [x] Banco de dados SQLite local (`pixelreader.db`, versão 8) com sincronização transacional em lote e tabelas para livros, estantes, desejos, marcadores (`book_bookmarks`) e citações/destaques (`book_quotes`).
- [x] Identidade visual com temas **Sistema**, **Dia** (branco limpo), **Papel** e **Escuro**, incluindo textura sutil (`PaperTextureOverlay`) e chips/botões segmentados sem checkmark visual.
- [x] Pipeline no GitHub Actions (`.github/workflows/release-apk.yml`) gerando APK `arm64` assinado por push na branch `main` e publicando notas legíveis a partir de `docs/Novidades.md`.
- [x] Verificação automática e manual de atualizações via GitHub Releases (`AppUpdateService` e `AppUpdateDialog`), com formatação limpa das novidades e download/instalação direta do APK no app.

## Biblioteca, Pastas e Gerenciamento

- [x] Seleção de uma ou mais pastas específicas do dispositivo para leitura de PDFs e EPUBs (evitando varredura global lenta por padrão).
- [x] Opção explícita **"Ler todos os documentos"** para escanear o armazenamento principal quando desejado.
- [x] Varredura de arquivos em `Isolate` separado (`compute`) para manter a interface responsiva.
- [x] Rastreamento de conteúdo por assinatura SHA-256 parcial (`file_fingerprint`), preservando progresso, favoritos, citações e marcadores mesmo quando livros são movidos entre pastas.
- [x] Gerenciamento por livro: **Ocultar da biblioteca** (sem apagar o arquivo do celular, com opção de restaurar itens ocultos), **Excluir arquivo do aparelho** com confirmação dupla e **Resetar biblioteca** (modo seguro mantendo histórico para arquivos movidos ou limpeza completa).
- [x] Geração lazy de capas (página 1 de PDFs e capa embutida de EPUBs) com fila sequencial e cache JPEG em disco.
- [x] Aba **Lendo Agora** e card de retomada rápida com barra de progresso.
- [x] Abas de **Estantes** (organização personalizada com mosaico de capas e tela interna em grade com modo de organização/reordenação ao segurar e arrastar e confirmação ao remover) e **Lista de Desejos** com capas e sinopses salvas em modo offline.
- [x] Busca por título/pasta/gênero/série, filtros por favoritos (ícone de estrela), **lidos**, **gênero** e **série** (ordenando volumes automaticamente), além de ordenação (Recentes, Título A-Z, Mais novos) e troca de abas mantida em memória sem delay.
- [x] Classificação automática como **Lido** ao atingir >=98% da leitura + alternância manual com gravação da data de conclusão (`finished_at`).
- [x] Aba **Citações** na Biblioteca reunindo citações e notas de todos os livros, com busca, filtros por livro/cor, salto direto à página, edição/exclusão e exportação para texto simples ou Markdown.
- [x] Modos de visualização da biblioteca: **Grade**, **Resumida** e **Completa**.
- [x] Tela de **Detalhes do livro** com autor, série/volume, status de lido, ano de lançamento, avaliação, sinopse com limpeza de entidades HTML, editor manual completo, busca online via **Apple Books + Open Library + Google Books + BrasilAPI (CBL)** (com detecção automática de **ISBN** em PDFs), seleção de **capa da galeria** ou download de capas alternativas e acesso a marcadores/citações do livro.

## Leitor de PDF

- [x] Abertura direta na última página lida com salvamento automático de progresso (classificando como **Lido** a partir de 98%).
- [x] Seleção de texto no **Modo Documento do PDF** com ações integradas de **Destacar / Citar**, **Significado** (Dicionário) e **Traduzir**.
- [x] Modo de leitura imersivo (barras superior e inferior retráteis ao tocar na tela).
- [x] Navegação rápida por slider de páginas e diálogo **"Ir para página"** ao tocar no indicador.
- [x] **Sumário embutido** do PDF com indentação hierárquica e salto direto ao capítulo.
- [x] **Miniaturas de páginas** em grade para navegação visual rápida em documentos longos.
- [x] **Busca interna** no texto do PDF com destaque direto na página, navegação entre ocorrências e lista com trecho de contexto.
- [x] **Histórico de saltos** com botão flutuante para voltar rapidamente à página anterior após pular via sumário, miniaturas, busca ou links internos.
- [x] **Modo Leitura (Reflow) opcional para PDF:** extrai texto corrido mantendo o **Modo Documento** como padrão, exibindo páginas com imagens embutidas, navegação por deslize lateral, normalização de ligaduras tipográficas (`ﬁ`, `ﬂ`, `ﬀ`, `ﬃ`, `ﬄ`, `ﬅ`, `ﬆ`, correção de espaços `fi`/`fl` e hífens duplos), remoção automática de rodapés `.indd` e seleção de texto para destaque, tradução ou dicionário.
- [x] Temas de leitura aplicados no leitor: **Dia**, **Sépia**, **Noite** e **Console**.
- [x] Botão para favoritar documento, recorte automático das margens laterais ao ler PDF em modo paisagem e seletor de orientação explícita (Rotação livre, Retrato, Paisagem Esquerda ou Paisagem Direita).
- [x] Barra superior simplificada com acesso rápido para **Marcar página** (com confirmação visual), **Buscar** e **Miniaturas/Sumário**, movendo ações secundárias para o menu `⋮`.
- [x] Navegação pelos botões físicos de volume quando os menus do leitor estiverem fechados.

## Leitor de EPUB

- [x] Parser leve de EPUB em `Isolate` separado (capítulos, entidades HTML/acentos, itálico/negrito, citações, imagens embutidas/capas, sumário e capa).
- [x] Leitura paginada em tela cheia com **deslize horizontal** entre páginas e capítulos, toque nas bordas/centro, layout preservado ao abrir/fechar menus e retomada automática na página exata onde o usuário parou.
- [x] Painel **`Aa` (Fonte e Layout)** compartilhado com o Modo Leitura do PDF: 7 fontes offline (`Serifa`, `Literária`, `Clássica`, `Slab`, `Sem Serifa`, `Lato`, `Mono`), tamanho de fonte, espaçamento entre linhas e parágrafos, margens (`Estreita`, `Média`, `Larga`), alinhamento (`Justificado` / `À esquerda`), cor da página e toggle **Animação de página** (transição 3D física simulando dobra real da folha).
- [x] Sumário de capítulos, busca textual em todo o livro com trecho de contexto e histórico de saltos.

## Marcadores, Citações, Tradução e Dicionário

- [x] **Marcadores de página/capítulo:** alternância rápida no leitor, listagem em painel unificado do livro (`ReaderAnnotationsSheet`) e acesso pela tela de detalhes.
- [x] **Destaques e Citações com notas:** seleção de texto nativa nos leitores EPUB e PDF Reflow (`ReaderSelectableRegion`) com ação **"Destacar / Citar"**, 4 cores de destaque (`HighlightColor`), nota opcional, realce visual inline no texto, gerenciamento centralizado na aba **Citações** da Biblioteca e exportação em Texto/Markdown.
- [x] **Dicionário e Tradutor gratuitos integrados:** ação **"Significado"** (Wikcionário PT + Free Dictionary API EN) e **"Traduzir"** (`TranslationService`) diretamente na seleção de texto e no menu `⋮` do leitor.

## Leitura em Voz Alta (TTS Multi-Motor em Segundo Plano)

- [x] Serviço nativo em primeiro plano no Android (`TtsPlaybackService.kt`) com notificação de mídia, suporte a tela bloqueada, pausa automática por perda de foco de áudio ou desconexão de fone, salvamento contínuo da página em segundo plano e salto automático em páginas que contêm apenas imagens.
- [x] Barra compacta de controle no leitor (`ReaderTtsBar`) com trecho anterior/próximo, play/pause, velocidade, progresso e preservação da barra em caso de erro de rede/síntese para permitir retry ou troca imediata de voz.
- [x] Seletor **`Vozes e ritmo`** (acessível pelo player e pelo menu `⋮` do leitor) organizado por idioma (`Português (BR)`, `Português (PT)`, `Inglês`, `Espanhol`, `Outros`) com 3 motores:
  - **Microsoft Edge Neural (Online):** síntese via WebSocket com catálogo curado e aviso de requisito de internet.
  - **Piper Neural (`sherpa_onnx`, 100% offline):** download direto de modelos selecionados no app e importação de pacotes `.tar.bz2`.
  - **Vozes nativas do sistema Android:** listagem deduplicada com rótulos amigáveis.

---

## Convenção de Atualização

- Sempre que uma tarefa de [Pendencias.md](Pendencias.md) for finalizada e verificada, registre-a aqui com `- [x]` na categoria correspondente para manter o histórico alinhado com o código.
