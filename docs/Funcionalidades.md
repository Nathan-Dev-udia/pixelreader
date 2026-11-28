# Funcionalidades Implementadas — PixelReader

Registro vivo do que o aplicativo já faz até o momento.

## Base do Projeto e Arquitetura

- [x] Projeto Flutter inicializado exclusivamente para Android (`pixelreader`).
- [x] Estrutura de documentação em `docs/` ([Arquitetura.md](file:///home/nathan/Projetos/flutter/pixelreader/docs/Arquitetura.md), [Pendencias.md](file:///home/nathan/Projetos/flutter/pixelreader/docs/Pendencias.md), [Funcionalidades.md](file:///home/nathan/Projetos/flutter/pixelreader/docs/Funcionalidades.md)).
- [x] Arquitetura modular simples (`models`, `core/database`, `core/services`, `core/theme`, `controllers`, `features`).
- [x] Banco de dados SQLite local (`pixelreader.db`) com sincronização transacional em lote e preservação do histórico de leitura.
- [x] Identidade visual inspirada no Kindle com tema **Papel (Claro)**, tema **Escuro** e opção de seguir o sistema.

## Biblioteca e Pastas

- [x] Seleção de uma ou mais pastas específicas do dispositivo para leitura de PDFs (evitando varredura global lenta por padrão).
- [x] Opção explícita **"Ler todos os documentos"** para escanear o armazenamento principal quando o usuário preferir.
- [x] Varredura de arquivos em `Isolate` separado (`compute`) para manter a interface fluida.
- [x] Geração lazy de capas a partir da página 1 dos PDFs com fila limitada (2 jobs simultâneos) e cache em disco.
- [x] Card **"Continuar lendo"** no topo da estante com barra de progresso e retomada direta.
- [x] Busca por título/pasta, filtro de favoritos e ordenação (Recentes, Título A-Z, Mais novos).
- [x] Modos de visualização da biblioteca: **Grade**, **Resumida** e **Completa**.

## Leitor de PDF

- [x] Abertura direta na última página lida com salvamento automático de progresso.
- [x] Modo de leitura imersivo (barras superior e inferior retráteis ao tocar na tela).
- [x] Navegação rápida por slider de páginas e diálogo **"Ir para página"** ao tocar no indicador.
- [x] **Sumário embutido** do PDF com indentação hierárquica e salto direto ao capítulo.
- [x] **Miniaturas de páginas** em grade para navegação visual rápida em documentos longos.
- [x] **Busca interna** no texto do PDF com destaque direto na página, navegação entre ocorrências e lista com trecho de contexto.
- [x] **Histórico de saltos** com botão flutuante para voltar rapidamente à página anterior após pular via sumário, miniaturas, busca ou links internos.
- [x] Temas de leitura aplicados no leitor: **Dia**, **Sépia**, **Noite** e **Console**.
- [x] Botão para favoritar documento e trava de orientação (livre, retrato ou paisagem) dentro do leitor.

---

## Convenção de Atualização

- Sempre que uma tarefa de [Pendencias.md](file:///home/nathan/Projetos/flutter/pixelreader/docs/Pendencias.md) for finalizada e verificada, registre-a aqui com `- [x]` na categoria correspondente para manter o histórico claro do que o app já entrega.
