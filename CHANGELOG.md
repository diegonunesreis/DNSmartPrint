# Changelog

## 0.1.0 — Fundação
- Criada base macOS SwiftUI com preview PDFKit e importação por painel/arraste.
- Adicionado serviço CUPS que passa argumentos em separado e não altera defaults globais.
- Adicionado armazenamento atômico de perfis JSON.

- Adicionada interface integrada com preview de layout, opções dinâmicas CUPS e histórico local.
- Adicionados testes de montagem de argumentos e renderização PDF sintética.

- Criado projeto Xcode nativo para app macOS, com bundle ID `com.dnsmarthome.DNSmartPrint` e scheme compartilhado para executar/testar.

- Seletor agora permite escolher pastas; lista os PDFs contidos para selecionar o documento de impressão.
- Adicionada importação e conversão local/offline de arquivos ZPL e `.txt` com ZPL usando o renderizador Go-ZPL. Etiquetas declaradas no arquivo mantêm as dimensões do código; quando faltam dimensões, usa-se o tamanho do perfil selecionado.
