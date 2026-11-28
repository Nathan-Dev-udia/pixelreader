# PixelReader

Um leitor de PDF completo desenvolvido em Flutter, inspirado no ReadEra, mas com um visual mais agradável, limpo e confortável para leitura — no estilo "Kindle".

## Visão Geral

- **Objetivo:** Oferecer uma experiência de leitura de PDFs rica em recursos (organização de biblioteca, marcadores, progresso de leitura, modos de visualização, etc.) aliada a uma interface minimalista e aconchegante.
- **Plataforma:** Exclusivo para **Android**.
- **Status atual:** Projeto inicializado.

## Diferenciais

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

## Como executar

Certifique-se de ter o Flutter SDK configurado e um emulador ou dispositivo Android conectado:

```bash
flutter pub get
flutter run
```
