# Impressão e parâmetros

O app consulta as impressoras e opções disponíveis com `/usr/bin/lpstat` e `/usr/bin/lpoptions` e envia trabalhos com `/usr/bin/lp`. Os programas são invocados com argumentos separados por `Foundation.Process`. Cada trabalho recebe explicitamente suas opções; os padrões globais do CUPS não são alterados.

## PDF e páginas

PDFs são ajustados ao tamanho de mídia escolhido usando PDFKit e Core Graphics. É possível selecionar todas as páginas ou informar páginas e intervalos, por exemplo `1-5, 8, 11-13`. A seleção é validada antes do envio. **Imprimir teste** envia uma cópia da primeira página selecionada. A seleção também é registrada no histórico para reimpressão.

Em impressoras de folha, o app usa os formatos anunciados pelo driver quando disponíveis. Caso o driver não publique formatos, apresenta tamanhos comuns e detecta as dimensões do PDF para manter o tamanho original quando necessário. Em rolos, o perfil define largura e altura da etiqueta, número de colunas e espaçamento, e o app calcula a largura total da mídia.

O layout permite escala, modo de dimensionamento (preencher, ajustar ou tamanho original), rotação, centralização e deslocamentos. As opções de impressora e os valores definidos no perfil são enviados em cada trabalho.

## ZPL

Arquivos `.zpl` e `.txt` que começam com comandos ZPL são convertidos localmente para PDF pelo renderizador empacotado com o app. O conteúdo não é enviado pela internet. A conversão usa dimensões declaradas no ZPL; quando elas faltam, estima o tamanho pelo conteúdo e usa o perfil como referência. Arquivos com várias etiquetas viram páginas separadas. Quando o ZPL contém uma etiqueta e o perfil selecionado prevê múltiplas colunas, a arte pode ser repetida nas colunas.

Ao importar ZPL, o app procura campos de texto repetidos com o mesmo conteúdo e fonte em posições praticamente idênticas. Se detectar sobreposição, pergunta se deve remover os campos repetidos ou manter o arquivo original. A opção **Mais leve** troca a fonte padrão A0 por uma fonte sem serifa em campos de texto não quebrados; campos com quebra automática permanecem como estão.

## Opções do driver

Opções como `OP_PrintSpeed`, `OP_PrintDensity` e offsets `OP_*` pertencem ao driver e podem variar por impressora. O app oferece valores que o CUPS publica, mantém as chaves e os valores originais ao enviar e não presume unidades ou significados que o driver não documenta. Densidade e velocidade só aparecem quando o driver publica esses controles.

## Histórico

O histórico guarda o caminho do documento original, as opções enviadas, o perfil e os parâmetros do layout; não copia o arquivo. A reimpressão depende de o documento original continuar acessível no mesmo caminho. Para trabalhos com seleção personalizada, as páginas escolhidas também são guardadas.
