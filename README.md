# PixelReader

Um leitor de PDF completo desenvolvido em Flutter, inspirado no ReadEra, mas com um visual mais agradável, limpo e confortável para leitura — no estilo "Kindle".

## Visão Geral

- **Objetivo:** Oferecer uma experiência de leitura de PDFs rica em recursos (organização de biblioteca, marcadores, progresso de leitura, modos de visualização, etc.) aliada a uma interface minimalista e aconchegante.
- **Plataforma:** Exclusivo para **Android**.
- **Status atual:** Projeto inicializado.

## Funções

- O usuário precisa direcionar um local do disposito ou mais que serão lidos os PDF's. Atualmente o ReadERA lê todos os pdf's do dispositivo, o que gera lentidão e fica dificil de identificar o que é útil na tela de "Todos os documentos". Mas podemos deixar fácil um "Ler todos os documentos".
- Sincronização via Google Drive: Salva e sincroniza automaticamente seus livros, documentos, progresso de leitura, marcadores, citações e notas entre diferentes dispositivos (celular e tablet), facilitando a troca de aparelho e protegendo seus arquivos contra exclusão acidental. Assim como no notbookLM vc consegue só puxar os livros que estão no seu drive, esse app poderia fazer algo parecido. Não sei a viabilidade
- Leitura em voz alta em segundo plano (TTS): Permite ouvir seus livros e documentos em segundo plano enquanto usa outros aplicativos ou até mesmo com a tela do celular bloqueada.   
- Seção unificada de Citações e Notas: Reúne todas as citações, anotações, marcadores e resenhas de todos os seus livros e documentos em um único menu centralizado.   Seção de Dicionário: Centraliza todas as palavras que você pesquisou ou salvou durante a leitura de diferentes obras em um só lugar.   
- Cores extras para destaques: Libera opções adicionais de cores para grifar trechos e organizar suas citações por categoria ou importância.   
- Fontes personalizadas ("Minhas fontes"): Permite importar e instalar seus próprios arquivos de fontes para personalizar a tipografia da leitura.   
- Miniaturas de páginas: Exibe uma visualização em miniaturas de todas as páginas do livro ou documento aberto, agilizando a navegação visual por arquivos longos.   
- Modos de visualização da biblioteca: Oferece layouts extras para exibir sua estante de livros, incluindo visualização completa, resumida, miniaturas e grade.
- suporte a EPUB, PDF, MOBI, AZW3, FB2, DOC, DOCX, RTF, TXT, CHM, DjVu, além de modo multijanela, divisão de documentos e leitura 100% offline
- Ao identificar um livro, opção de baixar metadados, como autor, ano lançamento, avaliações e capas alternativas. Mas por padrão, o app usa a própria capa do PDF.
- Sumário e histórico de saltos: Permite pular entre capítulos e voltar rapidamente para a página anterior caso você clique em uma nota de rodapé ou link interno.

- Notas de rodapé em pop-up: Em arquivos EPUB, FB2 e DOCX, clicar em uma referência exibe a nota em uma janela flutuante na própria tela, sem tirar você da página atual.

- Modo multijanela (tela dividida): Permite abrir dois livros ou documentos diferentes simultaneamente (lado a lado ou um acima do outro), ideal para comparar textos ou ler um livro em outro idioma junto com a tradução.

- Recorte automático de margens (PDF e DjVu): Remove espaços em branco excessivos ao redor das páginas, ampliando o texto na tela sem precisar dar zoom manual a cada página.

- Modo de coluna única para PDFs: Extrai o texto de PDFs densos ou em duas colunas e o reorganiza em fluxo contínuo ajustado à largura da tela (reflow), funcionando como um EPUB.

- Temas de leitura: Oferece modos pré-configurados como Dia, Noite (fundo escuro), Sépia e Console, além de ajuste fino de brilho deslizando o dedo na borda da tela.

- Controle tipográfico: Ajuste de fonte, tamanho, espaçamento entre linhas, margens, alinhamento (justificado ou à esquerda) e hifenização automática.

- Grifos e anotações: Permite selecionar trechos para destacar em cores diferentes, adicionar comentários pessoais e exportar todas as citações como texto ou arquivo.

- Dicionários integrados e tradução: Ao pressionar uma palavra, você pode consultar definições em dicionários offline instalados no aparelho (como ColorDict, GoldenDict, Livio) ou enviar o trecho direto para o Google Tradutor.

- Busca interna: Pesquisa palavras ou frases específicas dentro de todo o livro e lista todas as ocorrências com contexto.

- Orientação e bloqueio de tela: Permite travar a rotação em modo retrato ou paisagem independentemente da configuração geral do celular, além de ativar a virada de páginas pelos botões de volume.

## Como executar

Certifique-se de ter o Flutter SDK configurado e um emulador ou dispositivo Android conectado:

```bash
flutter pub get
flutter run
```
