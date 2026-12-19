# Guia de Publicação — Google Play Store (`PixelReader`)

Material pronto para copiar e colar no **Google Play Console** e publicar a **Política de Privacidade** do **PixelReader** (`com.ondapixel.pixelreader`), desenvolvido por **Onda Pixel**.

> [!IMPORTANT]
> Antes de publicar a Política de Privacidade, substitua `[seu-email@dominio.com]` pelo e-mail de suporte que você cadastrou na sua conta de desenvolvedor do Google Play.

---

## 1. Política de Privacidade (pronta para publicação)

Você pode copiar o texto abaixo para uma página pública (por exemplo, via **GitHub Pages** — veja o passo a passo na seção 5).

```markdown
# Política de Privacidade — PixelReader

**Última atualização:** Dezembro de 2026  
**Desenvolvedor:** Onda Pixel  
**Contato:** [seu-email@dominio.com]

Esta Política de Privacidade descreve como o aplicativo **PixelReader** (`com.ondapixel.pixelreader`) trata informações quando você o utiliza em dispositivos Android.

## 1. Resumo
O **PixelReader** é um leitor de documentos **PDF** e **EPUB** projetado para funcionar prioritariamente **offline**.  
- Não exigimos criação de conta nem login para usar o aplicativo.
- Não exibimos anúncios e não utilizamos SDKs de rastreamento, publicidade ou telemetria/analytics.
- Não coletamos, vendemos ou compartilhamos seus documentos ou anotações pessoais com terceiros para fins comerciais.

## 2. Acesso a arquivos e armazenamento local
- **Pastas selecionadas (SAF):** O PixelReader acessa arquivos `.pdf` e `.epub` exclusivamente nas pastas que você autoriza manualmente por meio do seletor nativo do sistema Android (*Storage Access Framework*). Você pode revogar ou remover qualquer pasta a qualquer momento nas configurações do aplicativo.
- **Banco de dados local:** Sua biblioteca indexada, progresso de leitura, marcadores, destaques, citações, notas, prateleiras, lista de desejos, capas em cache e preferências de tema ficam armazenados localmente apenas no seu dispositivo (SQLite e `SharedPreferences`).
- **Cache temporário:** Ao abrir livros armazenados em pastas autorizadas via SAF, o aplicativo pode manter uma cópia temporária em cache privado do app apenas para viabilizar a renderização e leitura fluida, removendo itens antigos automaticamente.

## 3. Recursos online opcionais (acionados apenas por você)
O aplicativo só realiza requisições de rede quando você aciona explicitamente um dos recursos abaixo:

- **Busca de metadados e capas de livros:** Quando você busca informações, sinopses, ISBN ou capas na tela de detalhes ou na Lista de Desejos, o título, autor ou ISBN digitado pode ser consultado em APIs públicas de catálogos bibliográficos (**Apple Books / iTunes Search API**, **Google Books API**, **Open Library** e **BrasilAPI / CBL**).
- **Dicionário integrado:** Quando você consulta o significado de uma palavra, o termo pesquisado é enviado às APIs públicas do **Wikcionário (Wikimedia)** ou **Free Dictionary API**.
- **Tradutor integrado:** Quando você solicita a tradução de um trecho selecionado, o texto selecionado é enviado a serviços públicos de tradução (**Google Translate** / **MyMemory**) para retornar a tradução na tela.
- **Leitura em voz alta (TTS):**
  - **Vozes nativas do Android** e **vozes neurais offline (Piper / `sherpa-onnx`)**: funcionam localmente no dispositivo, sem envio de texto pela internet. Caso você opte por baixar um modelo de voz offline Piper, o pacote do modelo é baixado diretamente do repositório público oficial (`github.com/k2-fsa/sherpa-onnx`).
  - **Vozes neurais online (Microsoft Edge TTS):** Apenas se você selecionar o motor online nas configurações de leitura em voz alta, os trechos de texto narrados são enviados temporariamente ao serviço de síntese de voz da Microsoft (`speech.platform.bing.com`) para gerar o áudio da narração.

Os provedores externos acima estão sujeitos às suas próprias políticas de privacidade ao receberem essas consultas sob demanda.

## 4. Permissões do Android utilizadas
- **`INTERNET`:** utilizada exclusivamente para os recursos online opcionais descritos na seção 3.
- **`FOREGROUND_SERVICE` e `FOREGROUND_SERVICE_MEDIA_PLAYBACK`:** utilizadas para manter a leitura em voz alta (TTS) funcionando em segundo plano e com a tela bloqueada, exibindo controles de mídia na notificação.
- **`WAKE_LOCK`:** utilizada para evitar interrupções na reprodução de áudio da leitura em voz alta com a tela desligada.
- **`POST_NOTIFICATIONS`:** utilizada para exibir o player de controle na área de notificações durante a leitura em voz alta (Android 13+).

## 5. Exclusão de dados e controle do usuário
Como seus dados de biblioteca e anotações ficam armazenados apenas no próprio aparelho:
- Você pode apagar sua biblioteca, progresso, citações, marcadores e histórico a qualquer momento em **Ajustes → Resetar tudo** (sem apagar seus arquivos originais de livros).
- A desinstalação do aplicativo remove permanentemente o banco de dados local e o cache armazenado no dispositivo.

## 6. Privacidade infantil
O PixelReader não é direcionado especificamente a crianças menores de 13 anos e não coleta intencionalmente informações pessoais identificáveis de crianças.

## 7. Alterações nesta Política
Esta Política de Privacidade pode ser atualizada periodicamente para refletir novos recursos do aplicativo. A data de revisão no topo indicará a versão vigente.

## 8. Contato
Em caso de dúvidas sobre privacidade ou sobre o funcionamento do PixelReader, entre em contato pelo e-mail: **[seu-email@dominio.com]**.
```

---

## 2. Segurança dos Dados (*Data Safety*) no Play Console

> [!NOTE]
> Como o PixelReader **não possui servidor próprio**, **não tem login** (na versão inicial sem aba Drive ativa) e **não usa SDKs de analytics/anúncios**, os dados trafegados vão apenas sob demanda do usuário para APIs públicas de dicionário, tradução, catálogo bibliográfico ou síntese de voz (sem coleta vinculada à identidade do usuário pelo desenvolvedor).

Sugestão de preenchimento no formulário **Segurança dos dados**:

1. **O app coleta ou compartilha algum dos tipos de dados de usuário obrigatórios?**
   - **Não** *(Observação importante: se em algum momento a revisão questionar o recurso de Tradutor/Dicionário/Edge TTS, você pode marcar **Sim** apenas para **"Informações e desempenho do app / Texto pesquisado ou processado de forma efêmera"** — marcando como **"Processado de forma efêmera"** (não armazenado), **"Não vinculado à identidade do usuário"**, **"Opcional"** e **"Criptografado em trânsito (HTTPS/TLS)"**. Para a primeira submissão sem telemetria/backend próprio, responder **Não** com a Política de Privacidade explicando as consultas opcionais costuma refletir corretamente que a Onda Pixel não coleta dados).*
2. **Todos os dados coletados são criptografados em trânsito?**
   - Todas as chamadas externas utilizam **HTTPS/WSS** (`brasilapi.com.br`, `www.googleapis.com`, `itunes.apple.com`, `openlibrary.org`, `pt.wiktionary.org`, `api.dictionaryapi.dev`, `translate.googleapis.com`, `api.mymemory.translated.net`, `speech.platform.bing.com`, `github.com`).

---

## 3. Declaração de Serviço em Primeiro Plano (`FOREGROUND_SERVICE_MEDIA_PLAYBACK`)

O Play Console vai pedir para justificar por que o aplicativo declara `FOREGROUND_SERVICE_MEDIA_PLAYBACK`.

- **Tipo de serviço:** Reprodução de mídia (`mediaPlayback`).
- **Justificativa pronta (Português):**
  > O PixelReader é um leitor de livros PDF e EPUB que oferece leitura em voz alta (Text-to-Speech) de livros e documentos longos. O serviço em primeiro plano (`TtsPlaybackService`) com tipo `mediaPlayback` permite que o usuário continue ouvindo a narração do livro em segundo plano ou com a tela do aparelho bloqueada, exibindo uma notificação persistente com controles de mídia (reproduzir, pausar, avançar página, voltar página e parar).

- **Justificativa pronta (Inglês — caso o formulário peça ou ajude a agilizar a revisão):**
  > PixelReader is a PDF and EPUB book reader that provides Text-to-Speech (TTS) audio narration for books and long documents. The `mediaPlayback` foreground service (`TtsPlaybackService`) enables continuous audio narration when the user switches apps or locks the screen, while displaying a persistent media notification with playback controls (play, pause, next page, previous page, and stop).

- **Se o console pedir um vídeo curto demonstrando o uso:**
  1. Abra qualquer PDF ou EPUB no PixelReader;
  2. Toque no menu do leitor e inicie **Ouvir (Leitura em voz alta)**;
  3. Puxe a barra de notificações mostrando os controles de mídia ativos;
  4. Bloqueie a tela ou volte para a tela inicial mostrando que a narração continua tocando com o controle de mídia visível.

---

## 4. Textos prontos para a Ficha da Loja (*Store Listing*)

### Nome do app (máx. 30 caracteres)
```text
PixelReader — Leitor PDF e EPUB
```
*(31 caracteres — se passar de 30 no campo do console, use `PixelReader: PDF e EPUB` com 23 caracteres ou apenas `PixelReader`)*

### Descrição curta (máx. 80 caracteres)
```text
Leitor offline de PDF e EPUB com marcações, dicionário e leitura em voz alta.
```
*(77 caracteres)*

### Descrição completa (máx. 4000 caracteres)
```text
O PixelReader é um leitor minimalista de PDF e EPUB pensado para leitura confortável, rápida e organizada — 100% offline e sem anúncios.

Escolha exatamente as pastas onde seus livros, apostilas e manuais estão salvos e tenha sua estante pessoal sempre à mão, sem varreduras lentas pelo celular inteiro.

RECURSOS PRINCIPAIS

• Leitura confortável em PDF e EPUB
  - Temas de leitura Dia, Sépia, Noite e Console (além de modos Sistema, Dia, Papel e Escuro no app).
  - Modo de coluna única (Reflow) para PDFs de texto corrido, com controle de fonte, tamanho, espaçamento e margens.
  - Animação 3D de virada de página no leitor fluido e virada pelos botões físicos de volume.
  - Sumário hierárquico, miniaturas de páginas, busca interna e histórico de saltos.
  - Controle explícito de orientação (Retrato, Paisagem ou Rotação livre).

• Marcações, notas e estudo
  - Destaques em 4 cores, notas pessoais e marcadores por livro.
  - Aba unificada de Citações para consultar e exportar todas as suas anotações em texto ou Markdown.
  - Dicionário e tradutor integrados direto na seleção de texto.

• Leitura em voz alta (TTS)
  - Ouça seus livros em segundo plano ou com a tela bloqueada usando controles de mídia na notificação.
  - Suporte a vozes nativas do Android, vozes neurais offline (Piper) e vozes neurais online.

• Biblioteca, prateleiras e lista de desejos
  - Visualizações em grade, lista resumida ou lista completa.
  - Prateleiras personalizadas com capas próprias e organização por arrastar e soltar.
  - Detecção automática de ISBN e busca opcional de sinopses, séries e capas.
  - Preservação automática do progresso, marcadores e citações mesmo se você mover o arquivo de pasta.
  - Lista de Desejos (Quero ler) para catalogar próximas leituras.

Desenvolvido por Onda Pixel.
```

---

## 5. Central Legal e Política de Privacidade (GitHub Pages)

As páginas públicas da **Onda Pixel** (Política de Privacidade e Exclusão de Conta/Dados) ficam hospedadas em um **repositório público separado**, permitindo manter o repositório do aplicativo privado se desejado e centralizar as políticas de todos os apps da marca em um único endereço.

- **Repositório público:** https://github.com/Nathan-Dev-udia/ondapixel-legal
- **Caminho local (Linux):** `/home/nathan/Projetos/html e css/ondapixel-legal`
- **URLs publicadas no GitHub Pages:**
  - **Central Onda Pixel:** `https://nathan-dev-udia.github.io/ondapixel-legal/`
  - **Política de Privacidade (PixelReader):** `https://nathan-dev-udia.github.io/ondapixel-legal/pixelreader/privacy-policy.html`
  - **Exclusão de Conta e Dados (PixelReader):** `https://nathan-dev-udia.github.io/ondapixel-legal/pixelreader/delete-account.html`
- **Estrutura do repositório:**
  - `index.html` — Hub da Onda Pixel com abas/filtros por categoria e cartões dos apps.
  - `pixelreader/privacy-policy.html` — Política de Privacidade atualizada (incluindo Firebase Auth/Cloud Firestore).
  - `pixelreader/delete-account.html` — Página de exclusão de conta e dados exigida pelo Google Play.
  - `assets/styles.css`, `assets/app.js` — Estilos (tema escuro/claro), fundo animado e interatividade.
  - `assets/onda-pixel-logo.png`, `assets/pixelreader-logo.png` — Identidade visual.
- **Contato configurado:** `nathan.dev.udia@gmail.com`
