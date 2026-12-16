# DN Smart Print

Aplicativo nativo para macOS para importar, visualizar e imprimir PDFs em impressoras CUPS, com foco em etiquetas térmicas.

## Funcionalidades

- Descoberta CUPS de impressoras e opções disponíveis no driver.
- Importação de PDF ou pasta por painel/arraste, seleção entre PDFs da pasta e preview PDFKit com navegação de páginas.
- Prévia renderizada no tamanho de papel escolhido.
- Perfis locais em JSON, com persistência automática.
- Layout PDF com escala, rotação, centralização e deslocamentos.
- Envio direto por `lp`, sem abrir a caixa de impressão do macOS.
- Teste limitado à primeira página, histórico local, pesquisa e repetição explícita.

O histórico guarda o caminho do PDF original e as configurações do trabalho. Ele não copia o PDF; reimpressão depende do arquivo permanecer no mesmo local. Trabalhos físicos só são enviados por ação explícita do usuário.

## Desenvolvimento

Requer Xcode com SDK macOS e Swift 6. Abra `DNSmartPrint.xcodeproj` no Xcode; use o scheme `DNSmartPrint` para executar o app ou rodar a suíte com `⌘U`. `Package.swift` permanece disponível para desenvolvimento do núcleo via SwiftPM. A impressora é consultada via `/usr/bin/lpstat` e `/usr/bin/lpoptions`.
