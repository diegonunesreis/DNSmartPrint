# DN Smart Print

Aplicativo nativo para macOS para preparar e imprimir etiquetas e documentos em impressoras disponíveis pelo CUPS. A interface é feita em SwiftUI; PDFKit e Core Graphics preparam a prévia e o arquivo enviado para impressão.

## Recursos

### Importação e prévia

- Consulte impressoras CUPS disponíveis e as opções publicadas por cada driver.
- Importe PDFs, arquivos `.zpl` e arquivos `.txt` que começam com código ZPL. Também é possível arrastar arquivos ou selecionar uma pasta com documentos.
- Navegue pelas páginas na prévia e veja o documento no tamanho de mídia selecionado.
- Para documentos com várias páginas, imprima todas ou informe páginas e intervalos, como `1-5, 8, 11-13`. A seleção é validada antes da impressão e atualiza a quantidade de folhas ou etiquetas.
- **Imprimir teste** envia uma cópia da primeira página selecionada.

### Etiquetas e folhas

- Para rolos de etiquetas, configure largura e altura de cada etiqueta, número de colunas e espaço entre colunas. O app calcula a largura total do rolo e atualiza a prévia.
- Para impressoras de folha, escolha os formatos publicados pelo driver. Quando o driver não publica tamanhos, o app oferece formatos comuns, como A3, A4, A5, A6, Carta e Ofício. Para PDFs, detecta o tamanho da página de origem.
- Ajuste o layout com escala, modo de dimensionamento, rotação, centralização e deslocamentos horizontal e vertical.
- Opções avançadas são descobertas no driver CUPS. Rótulos conhecidos são apresentados em português; chaves e valores originais continuam sendo enviados à impressora. Controles de densidade e velocidade só aparecem quando o driver os publica.

### ZPL

- Converta ZPL localmente em PDF para prévia e impressão. O conteúdo do arquivo não é enviado pela internet.
- Use as dimensões declaradas no ZPL; quando faltam, estima o tamanho pelo conteúdo e usa o perfil selecionado como referência.
- Se o ZPL tiver uma única etiqueta e o perfil usar várias colunas, o app pode repetir a etiqueta nas colunas configuradas.
- Ao detectar campos de texto repetidos praticamente na mesma posição, o app oferece remover essas sobreposições ou manter o arquivo como está.
- A opção **Mais leve** ajusta alguns textos curtos do ZPL. Ela não altera códigos de barras nem descrições longas.

### Presets, histórico e privacidade

- Crie, renomeie, exclua e selecione presets locais. Eles são armazenados como JSON versionado com gravação atômica. **Salvar** pede confirmação antes de gravar alterações; o menu ao lado cria um novo preset a partir das configurações atuais.
- Descarte alterações não salvas ou restaure o preset selecionado aos padrões originais. Restaurar padrões não grava automaticamente.
- O histórico local permite pesquisar e reimprimir trabalhos. As seleções de páginas são preservadas na reimpressão.
- O histórico guarda o caminho do arquivo original e os dados do trabalho, mas não copia o documento. Para reimprimir, o arquivo precisa continuar acessível nesse caminho.
- Operações com documentos são locais e offline. O app não usa telemetria nem backend. Imprimir é sempre uma ação explícita do usuário.

## Requisitos

- macOS 13 ou posterior.
- Impressoras configuradas no CUPS do macOS.
- Xcode com SDK macOS e Swift 6 para desenvolver ou compilar o projeto.

## Desenvolvimento

Abra `DNSmartPrint.xcodeproj` no Xcode, selecione o scheme `DNSmartPrint` e execute o app. Use `⌘U` para rodar a suíte automatizada; os testes não devem enviar trabalhos físicos para impressoras.

O projeto também inclui `Package.swift` para desenvolvimento via SwiftPM. A consulta e o envio de trabalhos usam `/usr/bin/lpstat`, `/usr/bin/lpoptions` e `/usr/bin/lp`, invocados com argumentos separados por `Foundation.Process`. Opções globais do CUPS não são alteradas.

## Distribuição

O workflow de release gera builds arm64 gratuitos, sem assinatura nem notarização, e prepara um rascunho de GitHub Release com ZIP e SHA-256. Na primeira abertura, o macOS pode exigir autorização manual em **Ajustes do Sistema → Privacidade e Segurança**. O processo de build, instalação e atualização está em [Distribuição para macOS](docs/DISTRIBUTION.md). O projeto inclui a biblioteca ZPL para arm64; a versão distribuída atualmente requer Apple Silicon.

## Documentação adicional

- [Impressão e parâmetros](docs/PRINTING.md)
- [Arquitetura](docs/ARCHITECTURE.md)
- [Distribuição para macOS](docs/DISTRIBUTION.md)
- [Avisos e licenças de terceiros](THIRD_PARTY_NOTICES.md)
