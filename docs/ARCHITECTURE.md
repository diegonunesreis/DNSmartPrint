# Arquitetura

A aplicação separa modelos, views e serviços. `CUPSService` usa `ProcessRunning` para permitir mocks e recebe argumentos por array. `PDFLayoutService` gera páginas PDF com dimensão física de etiqueta e aplica escala, rotação, centralização e deslocamento do layout. `PDFKitView` apresenta o documento e a página selecionada. `ProfileStore` e `PrintHistoryStore` persistem JSON local com escrita atômica em Application Support.

A `MainView` coordena a experiência e estado observável; chamadas CUPS e renderização são executadas em tarefas fora do ator principal. Uma evolução futura pode mover esse estado para ViewModel dedicado. O histórico armazena metadados e opções do trabalho, não uma cópia do PDF; assim a reimpressão só funciona enquanto o documento fonte permanecer no caminho registrado.
