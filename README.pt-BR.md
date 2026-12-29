# SessionShelf

> **O agente terminar uma tarefa não significa que você terminou de lidar com ela.** O SessionShelf cuida dessa diferença.

O SessionShelf reúne as sessões do Claude Code e do Codex, tanto dos aplicativos quanto do terminal, em uma faixa flutuante ou em um ícone na barra de menus do Mac. Veja o que está em andamento, quem aguarda sua resposta e o que já está pronto para revisar. O app lê os registros locais sem instalar *hooks* nem alterar as configurações dos agentes.

[Instalar no Mac](#instalar-no-mac) · [Primeiro teste](#primeiro-teste) · [Relatar um problema](https://github.com/josefelipetto/SessionShelf/issues/new) · [English](README.md)

[![Clique com o botão direito na sessão do Codex e escolha Adicionar aos favoritos. Quando a revisão da PR fica pronta, uma prévia aparece sob o ícone da barra de menus. O ponto azul continua até você abrir a revisão.](docs/session-shelf-pt.gif)](https://github.com/josefelipetto/SessionShelf/raw/refs/heads/main/docs/session-shelf-pt.mp4)

*Sessões fictícias* · [Ver os avisos de favoritas em ação (32 s, MP4)](https://github.com/josefelipetto/SessionShelf/raw/refs/heads/main/docs/session-shelf-pt.mp4) · [Captura de tela](docs/expanded.png)

## Leia agora, resolva depois

O Codex encontrou um bug na PR #482. Você abre a revisão e, logo em seguida, troca de janela para responder a uma pergunta do Claude Code. **A revisão continua na sua fila.**

Clique na **estrela** para manter a sessão no início da fila, mesmo depois do período selecionado. Quando corrigir o bug, clique em **Fechar** para tirar o cartão da faixa. A conversa continua aberta no agente. Na próxima resposta, o cartão volta com a estrela.

A faixa recolhida tem três contadores. O **balão âmbar com interrogação** conta as sessões que aguardam sua resposta ou aprovação. O **ponto azul** conta as sessões com mensagem não lida. O **anel verde-água** conta as que estão rodando. Clique em um contador para ver suas sessões ou nas janelas empilhadas para voltar à fila.

<img src="docs/compact.png" width="211" alt="Faixa compacta com contadores separados de perguntas, mensagens não lidas e sessões rodando.">

### Usar só a barra de menus

A **Faixa flutuante** vem ativada por padrão. Para deixar a tela livre, clique com o botão direito no ícone do SessionShelf perto do relógio e escolha **Exibição → Somente na barra de menus**. Passe o mouse sobre o ícone para espiar as sessões ou clique nele para manter a lista aberta. Clique em uma sessão para ir à conversa ou à aba do terminal.

Na barra de menus, as janelas empilhadas mostram os mesmos contadores para todos os grupos. Cada número conta sessões, mesmo que cheguem várias mensagens na mesma conversa. Contadores zerados desaparecem.

Clique no **ponto azul** da lista da barra de menus ou clique com o botão direito na linha ou no cartão e escolha **Marcar como lida**. A sessão sai da lista ativa sem abrir a conversa. Uma nova resposta traz a sessão de volta. Para recuperá-la antes disso, ative **Mostrar fechadas**, clique com o botão direito na sessão e escolha **Reabrir**.

Abrir a conversa pelo título tira o ponto azul e mantém o cartão na fila para você retomar depois. Passar o mouse mantém a mensagem como não lida. Perguntas continuam pendentes até o agente seguir adiante ou você fechar o cartão.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/menu-counters-dark.png">
  <img src="docs/menu-counters-light.png" width="117" alt="Uma pergunta, uma sessão não lida e duas em execução na barra de menus.">
</picture>

Quando um agente pede uma resposta ou aprovação, aparece um aviso breve abaixo do ícone. Clique nele para abrir a sessão. Se a barra estiver oculta ou outro menu estiver aberto, os avisos aguardam e aparecem um de cada vez. O SessionShelf ignora os pedidos que você já respondeu.

Quer acompanhar cada resultado de uma sessão? Clique nela com o botão direito e escolha **Adicionar aos favoritos**. O aviso de **Mensagem não lida**, com o ponto azul, aparece quando chega uma resposta nova ou quando você favorita uma sessão que já tem uma mensagem por ler. Nas demais sessões, a mensagem só atualiza o contador azul. Para parar de receber esses avisos extras, escolha **Remover dos favoritos**.

Você pode desativar os avisos no mesmo menu de opções. Para trazer a faixa de volta à posição salva, escolha **Exibição → Faixa flutuante**.

<img src="docs/menu-bar-pt.png" width="340" alt="A lista da barra de menus mostra quatro sessões fictícias do Claude Code e do Codex, cada uma com seu estado.">

## Instalar no Mac

O DMG inclui o SessionShelf para Macs com Apple silicon ou Intel e **macOS 14 ou posterior**. Você pode instalá-lo sem ferramentas de desenvolvimento.

1. Baixe o arquivo **.dmg** na [versão mais recente no GitHub](https://github.com/josefelipetto/SessionShelf/releases/latest) e abra-o no Finder.
2. Arraste **SessionShelf.app** para **Aplicativos**. Se já usou `make install`, encerre o SessionShelf e substitua a cópia em `~/Applications` para manter apenas uma instalação.
3. Ejete a imagem de disco e abra o **SessionShelf** pela pasta de destino. A faixa aparece no topo da tela e o ícone fica na barra de menus. Inicie uma sessão local do Claude Code ou do Codex para ver a atividade.

O app tem assinatura *ad hoc* e não foi notarizado pela Apple. Por isso, o macOS pode bloquear a abertura. Consulte o [guia da Apple para abrir apps com segurança](https://support.apple.com/pt-br/102445). Se houver bloqueio, você pode compilar o app localmente, desde que a política de TI permita.

### Compilar a partir do código-fonte

Você precisa das ferramentas de linha de comando da Apple com **Swift 5.10 ou posterior**. Se ainda não as tiver, execute `xcode-select --install` no Terminal e aguarde a instalação. Depois, execute os comandos abaixo. O projeto dispensa o Xcode completo e pacotes de terceiros.

```sh
git clone https://github.com/josefelipetto/SessionShelf.git
cd SessionShelf
make install
```

O instalador gera o ícone, assina o pacote localmente e abre `~/Applications/SessionShelf.app`.

Para experimentar sem instalar, use `make run` na pasta do projeto. O app será executado a partir de `build/`. Para ver a interface só com dados fictícios, use `make demo` e abra as imagens em `.build/previews/`.

### Abrir ao iniciar sessão

O início automático é opcional e vem **desativado por padrão**. Para ativá-lo na cópia instalada, marque **⋯ → Abrir ao iniciar sessão** (*Open at Login* em inglês). Se o macOS exigir aprovação, o app abrirá os **Itens de Início** nos Ajustes do Sistema para você autorizar o SessionShelf. O menu consulta o estado registrado no macOS e indica quando a aprovação ainda está pendente. Para desativar, desmarque a opção no mesmo menu.

Se o macOS não confirmar a alteração, clique em **Abrir Itens de Início** no aviso. Use **+** para adicionar a cópia instalada de **SessionShelf.app** ou **−** para removê-la.

## Primeiro teste

1. Inicie uma tarefa no Claude Code ou no Codex. Se puder, deixe outra sessão aberta no mesmo projeto para conferir se o clique leva à conversa certa.
2. Passe o mouse sobre a faixa e use o alfinete para manter o painel aberto. Observe a mudança de **Processando** para **Responder** ou **Revisar**.
3. Clique em um cartão. Volte à faixa e escolha **Fechar**. Para trazê-lo de volta, use **⋯ → Mostrar fechadas** e clique em **Reabrir**. Uma nova resposta do agente também traz o cartão de volta.
4. Se nada aparecer, confira o filtro **Todas** e o período em **⋯ → Atividade recente**. O padrão é de 24 horas. Também há opções de 8 horas, 3 dias e 7 dias.

Na primeira abertura, as respostas disponíveis dentro do período selecionado entram na fila. O SessionShelf acompanha as leituras feitas pelo próprio app.

### Enviar feedback

Nas [issues do projeto](https://github.com/josefelipetto/SessionShelf/issues), informe a versão do macOS, se usou o app ou o terminal, os passos para reproduzir o problema, o que esperava e o que aconteceu. Para problemas de navegação, diga qual terminal usou e se o clique abriu a aba errada ou nenhuma aba.

Antes de compartilhar uma captura, ative o **Modo privado** pelo ícone do olho e confira toda a imagem. Evite publicar conversas, caminhos, IDs de sessão, nomes de projetos, chaves ou arquivos de configuração. Se precisar de um exemplo visual, prefira as imagens de `make demo`.

## O que aparece na fila

| Estado | O que significa |
| --- | --- |
| **Responder** | O app detectou uma pergunta ou um pedido de aprovação. |
| **Falhou** | O turno terminou com erro. Abra a sessão para conferir. |
| **Revisar** | O agente terminou uma resposta que continua na sua fila. |
| **Processando** | O agente continua trabalhando. |
| **Em pausa** | A sessão está parada, sem resultado novo para revisar. |

O filtro de um contador respeita o grupo selecionado e inclui as sessões de todas as páginas. Clique nas janelas empilhadas para voltar a todas as sessões.

Clique na estrela de um cartão para favoritar a sessão. Os favoritos aparecem primeiro em qualquer ordenação e continuam mostrando o estado atual do agente. Clique na estrela novamente para remover a sessão dos favoritos.

### Organizar sessões

- Use os filtros **Trabalho** e **Pessoal** para ver as sessões de cada grupo.
- Clique com o botão direito no cartão para escolher a **Prioridade** ou **Editar etiquetas…**. A prioridade padrão é **Normal**. Separe as etiquetas por vírgulas, como `PR, Backend`. Salve o campo vazio para removê-las.
- O botão **↑↓** ordena as sessões por prioridade, primeira etiqueta em ordem alfabética, estado ou atividade recente. A escolha fica salva.
- Para organizar à mão, escolha **↑↓ → Ordem manual**. Arraste pela alça de um cartão e solte na metade esquerda ou direita de outro para colocá-lo antes ou depois. Pelo botão direito, também dá para movê-lo para a página anterior ou seguinte. Os favoritos continuam no início e a ordem fica salva neste Mac.
- Em **⋯ → Sessões por página**, escolha de 1 a 12 cartões na mesma linha. O padrão é quatro. O painel lembra a escolha e permite rolagem horizontal quando faltar espaço.

<details>
<summary>Veja doze sessões lado a lado</summary>

<img src="docs/page-12-pt.png" width="1200" alt="Doze cartões do Claude Code e do Codex na mesma linha, com os detalhes da sessão selecionada abaixo.">

</details>

### Grupos por pasta

Abra **⋯ → Grupos por pasta…** e escolha **+ Pasta de trabalho…** ou **+ Pasta pessoal…**. Você pode selecionar várias pastas, trocar o grupo de uma regra ou removê-la sem alterar a pasta. Clique em **Salvar** para aplicar as regras na hora.

Cada regra vale para a pasta escolhida e suas subpastas. A mais específica tem preferência. Por exemplo, você pode definir `~/Code` como **Trabalho** e `~/Code/Hobbies` como **Pessoal**. O grupo escolhido manualmente no cartão prevalece sobre as regras. Para desfazer essa exceção, clique com o botão direito no cartão e escolha **Usar pasta para definir grupo**.

Por padrão, o app classifica as sessões sem regra pelos nomes das pastas, como `Personal`, `Pessoal`, `Work`, `Trabalho` e `Projects`. Desmarque a classificação automática para deixar essas sessões **Sem grupo**.

<details>
<summary>Veja um exemplo com uma pasta pessoal dentro de uma pasta de trabalho</summary>

<img src="docs/folders-pt.png" width="540" alt="A pasta Code está no grupo Trabalho e a subpasta Hobbies está no grupo Pessoal.">

No modo privado, a lista mostra pastas numeradas. Marque **Mostrar caminhos** para identificar as pastas durante a edição.

</details>

### Faixa, monitor e idioma

No modo **Faixa flutuante**, clique nele para fixar ou recolher o painel. Use o botão direito para abrir as opções. O ícone do olho oculta títulos, pastas, etiquetas e mensagens. Com a prévia ativa, o painel mostra até duas linhas da última mensagem disponível.

Arraste pelos **seis pontos à esquerda** da faixa, aberta ou recolhida, inclusive para outro monitor. A posição fica salva em relação à área útil da tela e acompanha mudanças de resolução e de tamanho do painel. Se o monitor for desconectado, a faixa aparece na tela principal e volta ao monitor escolhido quando ele estiver disponível. Use **⋯ → Tela** para trocar de monitor ou **⋯ → Voltar ao topo central** (*Move to Top Center*) para recentralizar.

Em **⋯ → Idioma** (*Language*), escolha **Seguir o sistema**, **Português**, **English** ou **Español**. A troca é imediata e fica salva. No modo automático, o app usa o primeiro idioma compatível da lista do macOS. Se nenhum for compatível, usa o inglês. Títulos, mensagens e etiquetas mantêm o idioma original.

## Quais sessões o clique abre

| Origem | Como o SessionShelf localiza a sessão |
| --- | --- |
| Codex para macOS | Valida o ID da conversa e envia o link diretamente ao Codex. |
| Claude Desktop, aba Code | Com acesso à Acessibilidade, procura uma janela que já exiba a sessão. Se não encontrar, procura a conversa na barra lateral visível do Claude. |
| Claude Code no terminal | Procura a aba ou o painel pelo processo e pelo identificador do terminal (TTY) no Terminal ou iTerm2. |
| Codex no terminal | Identifica a sessão pelo arquivo de histórico ou de bloqueio aberto pelo processo e procura a aba pelo TTY. No iTerm2 também pode reconhecer o ID no título. |

Para reutilizar uma janela do Claude, clique com o botão direito no ícone do SessionShelf na barra de menus, escolha **Permitir foco de janelas…** e ative o **SessionShelf** em **Ajustes do Sistema → Privacidade e Segurança → Acessibilidade**. Ao clicar numa sessão, o SessionShelf consulta localmente os títulos e identificadores das janelas e os links da barra lateral. Ele não lê mensagens pela interface do Claude. O Codex, a fila e os avisos funcionam sem essa permissão.

O SessionShelf só envia o link de retomada quando o Claude está fechado. Com o Claude em execução, procura a janela ou a conversa na barra lateral. Se não confirmar a sessão, mantém a mensagem como não lida. Sem acesso à Acessibilidade, consegue trazer o Claude para a frente, mas pode ser necessário selecionar a conversa manualmente.

Se o foco parar de funcionar após substituir uma versão com assinatura ad hoc, confira a entrada em Acessibilidade. No Mac de teste, o botão continuou ligado para a versão anterior. Remover a entrada antiga e adicionar a cópia instalada do SessionShelf restaurou o acesso.

Se a aba do terminal não puder ser identificada, use **Copiar retomada** e cole o comando no terminal, na pasta do projeto. Antes de executá-lo, confira se a sessão ainda está rodando em outra janela. A retomada depende da ferramenta de linha de comando instalada e do histórico local. O SessionShelf não digita comandos, não responde a perguntas nem concede permissões em seu nome.

### Se a aba do terminal não abrir

No iTerm2, o clique restaura a janela minimizada e seleciona a aba e o painel da sessão. Se o macOS negar acesso, habilite o terminal em **Ajustes do Sistema → Privacidade e Segurança → Automação → SessionShelf** e clique no cartão novamente. A fila continua funcionando mesmo se você recusar a permissão.

Quando vários clientes do Codex compartilham um servidor, o processo que mantém o histórico aberto pode ser o mesmo para várias abas. No iTerm2, use `/title` no Codex e inclua `thread-id` no título. O app só usa essa alternativa se encontrar o ID em um único painel que esteja executando o Codex. A pasta do projeto sozinha não identifica a aba.

Para Terminator, tmux, cmux, terminais integrados a IDEs, SSH ou uma aba fechada, use **Copiar retomada** na pasta do projeto.

## Dados locais e limites

O SessionShelf funciona sem conta adicional. A cada dois segundos, consulta os registros locais em segundo plano. O acesso ao SQLite é somente leitura. O app não altera a configuração do Claude ou do Codex, não instala *hooks* e não usa telemetria, cliente de rede ou serviço externo de resumo.

- Para o **Codex**, lê os bancos locais em `~/.codex/` e, para históricos antigos, os últimos 512 KiB do arquivo de sessão.
- Para o **Claude Code**, lê os registros em `~/Library/Application Support/Claude/claude-code-sessions` e `~/.claude/sessions`, além dos últimos 256 KiB das transcrições principais em `~/.claude/projects`.
- O arquivo `~/Library/Application Support/SessionShelf/decisions.json` guarda IDs, grupos escolhidos manualmente, prioridades, etiquetas, marcações e hashes usados para identificar mensagens lidas e revisões fechadas. As etiquetas ficam em texto simples no Mac. O arquivo não inclui conversas nem caminhos dos projetos.
- O app guarda as regras de grupo e os caminhos das pastas escolhidas no `UserDefaults` do macOS, junto com as preferências de idioma, ordenação, posição, monitor e privacidade. O macOS gerencia o início automático.

Os formatos internos podem mudar. O app deduz o estado de cada sessão pelos dados disponíveis. Uma aprovação que só existe na memória do cliente pode passar despercebida. Uma pergunta em texto comum pode aparecer como **Revisar**. A fila cobre as sessões locais dos agentes e pode não incluir chats comuns do Claude ou ChatGPT, tarefas exclusivamente remotas ou configurações em diretórios personalizados.

### Diagnóstico e testes

- `make diagnose` consulta as últimas 24 horas e informa idioma, contagens, estados, registro dos links e tempo de leitura, sem abrir conversas. Revise a saída antes de compartilhá-la.
- `make test` usa bancos e transcrições fictícios para testar a fila e a navegação. Também compila os AppleScripts, renderiza a interface e simula o arraste e a restauração da posição em um painel oculto com preferências isoladas. Dispensa o XCTest.
- Para recriar os vídeos e GIFs com sessões fictícias, instale o FFmpeg e execute `make demo-video` no Mac.

### Atualizar

Se usa o DMG, encerre o app em **⋯ → Sair do SessionShelf**. Baixe o novo DMG na [versão mais recente](https://github.com/josefelipetto/SessionShelf/releases/latest), abra a imagem e substitua o app na pasta onde já está instalado. Ejete a imagem e abra a cópia instalada.

Se prefere continuar compilando o código-fonte, encerre o app e execute `git pull --ff-only` e `make install` na pasta do projeto.

### Desinstalar

Se ativou o início automático, desmarque **⋯ → Abrir ao iniciar sessão**. Encerre o SessionShelf e mova a cópia instalada em `/Applications` ou `~/Applications` para a Lixeira. Para apagar também as marcações e etiquetas, remova `~/Library/Application Support/SessionShelf/`.
