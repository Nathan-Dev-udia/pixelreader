# Pendências — PixelReader

Lista de tarefas e funcionalidades planejadas para o desenvolvimento do **PixelReader**. Conforme cada item for concluído, ele deve ser marcado e registrado em [Funcionalidades.md](file:///home/nathan/Projetos/flutter/pixelreader/docs/Funcionalidades.md).

## Infraestrutura e Distribuição (Cloudflare R2)

- [x] Criar bucket no Cloudflare R2 para hospedar o APK e o JSON de versão (sem publicação na Play Store).
- [ ] Definir `applicationId` definitivo no Android (ex.: `com.nathan.pixelreader`) antes do primeiro build de release.
- [ ] Configurar build do APK de release e upload do APK + JSON de metadados no Cloudflare R2 (mesmo padrão do projeto `pixelplanner`).
- [ ] Implementar verificação de atualização no app via JSON hospedado no Cloudflare R2.

## Base do Projeto e Identidade Visual (Estilo Kindle)

- [x] Definir tema, tipografia e interface limpa/confortável inspirada no Kindle.
- [x] Estruturar arquitetura do app e persistência local (biblioteca, progresso, favoritos e cache de capas) com funcionamento 100% offline.
- [ ] Expandir persistência local para notas, citações, marcadores e palavras salvas do dicionário.

## Biblioteca e Gerenciamento de Arquivos

- [x] Permitir ao usuário escolher uma ou mais pastas específicas do dispositivo para leitura de documentos (evitando varredura global lenta por padrão).
- [x] Adicionar opção rápida/explícita de "Ler todos os documentos" do dispositivo.
- [x] Modos de visualização da biblioteca: completa, resumida e grade.
- [ ] Adicionar modo de visualização em miniaturas focado em capas.
- [x] Usar a própria capa do arquivo (PDF) como capa padrão.
- [x] Opção de baixar metadados ao identificar um livro (autor, ano de lançamento, avaliações e capas alternativas).

## Formatos Suportados

- [x] Suporte básico a PDF (leitura, progresso, capa, navegação e Modo Leitura Reflow opcional).
- [x] Suporte a EPUB (leitura estilo Kindle, capa, sumário e busca).
- [ ] Suporte a MOBI, AZW3, FB2, DOC, DOCX, RTF, TXT, CHM e DjVu.

## Experiência de Leitura e Navegação

- [x] Temas de leitura: Dia, Noite (cinza-carvão), Sépia e Console.
- [ ] Ajuste fino de brilho deslizando o dedo na borda da tela.
- [x] Controle tipográfico (EPUB e PDF Reflow): fonte, tamanho, espaçamento entre linhas e parágrafos, margens e alinhamento (justificado ou à esquerda).
- [ ] Hifenização automática no leitor fluido.
- [ ] Fontes personalizadas ("Minhas fontes"): importar e instalar arquivos de fonte próprios.
- [x] Miniaturas de páginas para navegação visual rápida em arquivos longos.
- [x] Sumário (navegação entre capítulos) e histórico de saltos (voltar rapidamente após clicar em links internos ou notas de rodapé).
- [x] Busca interna no livro listando ocorrências com contexto.
- [x] Orientação e bloqueio de tela (retrato/paisagem independente do sistema).
- [ ] Virada de páginas pelos botões de volume.

## Recursos Avançados de Documentos

- [ ] Recorte automático de margens (PDF e DjVu).
- [x] Modo de coluna única (reflow) opcional para PDFs de texto corrido.
- [ ] Notas de rodapé em pop-up (EPUB, FB2 e DOCX).
- [ ] Modo multijanela (tela dividida lado a lado ou um acima do outro) e divisão de documentos.

## Grifos, Anotações e Dicionário

- [ ] Grifos e anotações com cores extras para destaques (por categoria/importância), comentários pessoais e exportação de citações como texto ou arquivo.
- [ ] Seção unificada de Citações, Notas, Marcadores e Resenhas de todos os livros.
- [ ] Integração com dicionários offline instalados no Android (ColorDict, GoldenDict, Livio) e envio de trechos para o Google Tradutor.
- [ ] Seção unificada de Dicionário reunindo palavras pesquisadas ou salvas durante a leitura.

## Áudio e Sincronização

- [ ] Leitura em voz alta em segundo plano (TTS), funcionando com outros apps abertos ou tela bloqueada.
- [ ] Aba lateral (`Drawer`) com opção **Drive** (ícone do Google Drive) para navegar em pastas/arquivos do Drive, abrir documentos direto no leitor sem baixar definitivamente (streaming/cache temporário) e oferecer botão para baixar offline.
- [ ] Sincronização via Google Drive (progresso de leitura, marcadores, citações e notas entre dispositivos).
