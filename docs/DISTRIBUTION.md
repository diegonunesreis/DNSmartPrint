# Distribuição para macOS

O projeto pode gerar e distribuir um app sem assinatura e sem conta paga do Apple Developer Program. Ao criar uma tag `vMAJOR.MINOR.PATCH`, o GitHub Actions compila o scheme `DNSmartPrint` em Release, usando um runner Apple Silicon com macOS 26 e Xcode 26.6. O workflow empacota o app, calcula o SHA-256 e reúne os arquivos em um rascunho de GitHub Release. Revise e publique o rascunho manualmente.

Como o app não tem assinatura Developer ID nem notarização, o Gatekeeper pode impedir a primeira abertura ou mostrar um aviso de desenvolvedor não identificado. O usuário precisa autorizar a abertura manualmente. O macOS não consegue verificar a identidade do publicador nem uma aprovação da Apple para esse pacote.

## Gerar um release

O workflow não usa certificados, chaves Apple ou GitHub Actions secrets.

1. Confirme que a versão e o changelog estão atualizados e que o commit de release compila.
2. Crie e envie uma tag anotada:

   ```sh
   git tag -a v1.2.3 -m "DN Smart Print 1.2.3"
   git push origin v1.2.3
   ```

3. Acompanhe **Actions → Release macOS app**. Quando terminar, confira o ZIP, o checksum, `build-info.txt` e os avisos de terceiros no rascunho.
4. Publique o rascunho depois da revisão.

O pacote atual é arm64 porque `DNSmartPrint/Resources/libzpl.dylib` só contém essa arquitetura. O workflow seleciona Xcode 26.6, compila para arm64 e registra o commit, a versão do Xcode e o macOS no arquivo de informações do build. Isso torna o processo reproduzível a partir dos mesmos fontes e ambiente; não promete um ZIP byte a byte idêntico, pois metadados e timestamps do empacotamento podem variar.

### Build manual

Com Xcode 26.6 selecionado e uma árvore Git limpa, execute:

```sh
./scripts/release-macos.sh 1.2.3
```

O script grava o ZIP, o checksum SHA-256, os avisos de terceiros e os dados do build em `dist/`. Não assina, notariza nem publica o app.

## Instalação

1. Baixe `DNSmartPrint-VERSAO-arm64.zip` da página do release e, se quiser, confira o arquivo `.sha256`:

   ```sh
   shasum -a 256 -c DNSmartPrint-VERSAO-arm64.zip.sha256
   ```

2. Extraia o ZIP e mova `DNSmartPrint.app` para **Aplicativos**.
3. Tente abrir o app. Se o macOS bloquear a abertura, abra **Ajustes do Sistema → Privacidade e Segurança**, localize o aviso sobre o DN Smart Print e escolha **Abrir Mesmo Assim**. Confirme a decisão na próxima janela.

Só autorize a abertura se você confia na origem do download. Esse passo é necessário porque o pacote não tem assinatura Developer ID nem notarização da Apple.

O app exige macOS 13 ou posterior e Apple Silicon. Impressoras e filas continuam sendo geridas pelo CUPS do macOS.

## Atualização e remoção

Para atualizar, feche o DN Smart Print, baixe e extraia a nova versão e substitua o app em **Aplicativos**. Perfis e histórico ficam em `~/Library/Application Support/DNSmartPrint/` e permanecem durante a substituição. Documentos usados no histórico não são copiados pelo aplicativo.

Para remover, feche o app e mova `DNSmartPrint.app` para o Lixo. Se também quiser apagar perfis e histórico, remova `~/Library/Application Support/DNSmartPrint/`.

Leia também os [avisos e licenças de terceiros](../THIRD_PARTY_NOTICES.md).

## Atualizações dentro do aplicativo

O menu **DN Smart Print → Verificar atualizações…** consulta o release público mais recente no GitHub. A verificação automática é opcional nas preferências e ocorre no máximo uma vez por dia. O download e a instalação exigem uma ação do usuário.

O ZIP é autenticado com Ed25519 antes da extração. A chave pública é incorporada ao aplicativo durante o release. O instalador local verifica a identidade e a versão do app e prepara a substituição na pasta de destino. Se a pasta não permitir gravação, mova o app para uma pasta gravável e tente novamente. O processo mantém a versão anterior até a substituição e tenta restaurá-la se a movimentação falhar. Os dados do usuário ficam fora do pacote.

### Configurar a chave de publicação

Esta configuração é necessária antes de gerar o primeiro release com atualização interna. A chave privada deve permanecer a mesma entre releases. Guarde uma cópia segura em um gerenciador de senhas. A perda da chave impede que instalações existentes aceitem novos pacotes assinados com outra chave.

1. Em um Mac confiável, execute `swift scripts/update-signing.swift --generate`. Guarde o resultado diretamente em um gerenciador de senhas. Não inclua a chave em arquivos versionados ou logs.
2. No GitHub, abra **Settings → Secrets and variables → Actions → New repository secret**.
3. Crie o secret `UPDATE_SIGNING_KEY` com o valor Base64 gerado.
4. Crie e envie a tag conforme as instruções acima. O workflow gera também o arquivo `.zip.sig`. Revise e publique o release em rascunho.

Para um build manual de release, forneça `UPDATE_SIGNING_KEY` no ambiente do processo que executa `scripts/release-macos.sh`. Builds comuns do Xcode não incluem a chave pública e não conseguem instalar atualizações. Instalações anteriores à introdução do atualizador precisam ser substituídas manualmente uma vez.

O atualizador aceita releases estáveis para Apple Silicon. Repositórios privados exigiriam um mecanismo de autenticação adicional, que não está incluído. A assinatura Ed25519 autentica o pacote para o atualizador e não substitui a assinatura Developer ID ou a notarização da Apple.
