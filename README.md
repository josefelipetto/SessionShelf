# SessionShelf

Uma faixa flutuante no Mac para acompanhar o que o Claude Code e o Codex estão fazendo e o que ficou para você resolver.

![Faixa expandida com dados fictícios](docs/expanded.png)

A faixa ocupa 36 pontos quando recolhida. Passe o mouse para ler a última mensagem, clique em um cartão para ir à sessão e use o alfinete para manter o painel aberto. A fila é local e funciona sem conta adicional.

![Faixa compacta com o total de pendências e as sessões em processamento](docs/compact.png)

## Posição e monitor

Arraste pelos **seis pontos à esquerda** da faixa, aberta ou recolhida. Solte no lugar desejado, inclusive em outro monitor. A faixa salva a posição e a tela automaticamente. Ao abrir, recolher ou mudar a resolução, ela mantém a posição proporcional na área útil da tela.

Se você desconectar o monitor escolhido, a faixa aparece na tela principal e volta ao monitor anterior quando ele estiver disponível. Para trocar de tela pelo menu, use **⋯ → Tela**. Para centralizar a faixa no alto do monitor atual, use **⋯ → Voltar ao topo central** ou **Move to Top Center** em inglês.

## Idioma

Em **⋯ → Idioma**, escolha **Seguir o sistema**, **Português**, **English** ou **Español**. Em inglês o menu se chama **Language**. A troca é imediata e a escolha fica salva. Na seleção automática, o app usa o primeiro idioma compatível da lista do macOS e recorre ao inglês se a lista não tiver nenhum dos três.

Títulos, mensagens e etiquetas escritas por você mantêm o idioma original.

## Onde funciona

| Origem | Identificação | Ao clicar |
| --- | --- | --- |
| Codex no app ChatGPT | Conversa local no índice do Codex | Abre a conversa pelo ID |
| Claude Desktop, aba Code | ID da sessão do aplicativo | Abre a sessão local na aba Code |
| Claude Code no terminal | Registro do processo e histórico da CLI | Procura a aba pelo PID e TTY no Terminal ou iTerm2 |
| Codex no terminal | Índice e histórico do Codex | Procura o processo com o histórico aberto e um TTY identificável. No iTerm2 também pode reconhecer o ID no título |

Quando a aba não pode ser identificada, use **Copiar retomada** e cole o comando na pasta do projeto. O app não digita no terminal, não responde a perguntas nem concede permissões em seu nome. Antes de retomar, verifique se a sessão ainda está executando em outra janela.

## Instalar e testar

Requer macOS 14 ou posterior, Swift 5.10 ou posterior e as ferramentas de linha de comando da Apple. Sem dependências externas. Para atualizar uma cópia instalada, saia primeiro pelo menu do SessionShelf.

```sh
make test
make install
```

O instalador gera o ícone, assina localmente o pacote e abre `~/Applications/SessionShelf.app`. Não configura início automático e não modifica os arquivos de configuração do Claude ou do Codex. A assinatura é ad hoc, sem notarização da Apple.

- `make run` abre a compilação de produção em `build/` sem instalar.
- `make diagnose` lê as últimas 24 horas e informa apenas contagens, estados, registro dos links e tempo de leitura. Não abre conversas.
- `make test` usa bancos e transcrições sintéticos, testa a fila e os roteadores, compila os AppleScripts e renderiza a interface com exemplos fictícios. Também simula o arraste e a restauração da posição em um painel oculto, com preferências isoladas. Não precisa de XCTest ou do Xcode completo.
- `make demo` gera prévias em `.build/previews/`. Não usa dados reais.

## Usar no dia a dia

- **Responder** sinaliza uma pergunta ou aprovação detectada. **Falhou** indica que o turno terminou com erro.
- **Revisar** significa que o agente terminou uma resposta. Abrir a conversa não elimina a pendência. Na primeira execução, respostas anteriores no período selecionado também entram na fila.
- **Comigo** mantém a sessão na fila além do período selecionado enquanto estiver disponível na origem. Uma pergunta ou execução em andamento preserva seu indicador próprio e mostra um marcador.
- **Resolver** encerra a pendência local da resposta atual. Um novo resultado reaparece. Em **Mostrar resolvidas**, clique em **Reabrir** para desfazer.
- **Processando** e **Em pausa** não contam como decisões pendentes. O contador verde mostra quantos agentes estão trabalhando no grupo selecionado, mesmo nas páginas seguintes. Clique nele para ver só essas sessões. O filtro sai ao recolher o painel ou quando a última execução acaba.

### Prioridades e etiquetas

Selecione o cartão com o mouse e abra a bandeira para escolher **Urgente**, **Alta**, **Normal** ou **Baixa**. A prioridade inicial é Normal. O menu do botão direito também oferece essas opções. A prioridade permanece na sessão durante novos turnos.

Em **Etiquetas**, digite nomes separados por vírgulas, por exemplo *PR, Backend*. Para removê-los, salve o campo vazio. O modo privado oculta as etiquetas e desativa a edição delas.

O botão **↑↓** ordena por prioridade, primeira etiqueta em ordem alfabética, status ou atividade mais recente. A escolha fica salva. Por padrão, prioridades mais altas vêm antes e o desempate usa o estado da sessão e a atividade recente. Ao incluir as resolvidas, elas ficam no fim.

O indicador da barra de menus conta as pendências de todos os grupos. Um clique fixa ou recolhe o painel. O botão direito abre opções de monitor, privacidade, período de 8 horas a 7 dias e saída. O olho oculta títulos, pastas e mensagens. A prévia mostra até duas linhas da última mensagem disponível.

A classificação usa as pastas do projeto. Caminhos com `Personal` ou `Pessoal` são pessoais. Outros projetos sob `Projects`, `Work` ou `Trabalho` entram em Trabalho. O restante fica sem grupo. Para corrigir uma sessão, use o botão direito no cartão ou o menu de três pontos da própria conversa.

## Terminal

O macOS pode pedir permissão de Automação ao focar o Terminal ou iTerm2 pela primeira vez. Sem essa permissão, a leitura da fila continua funcionando. Em caso de recusa, confira Ajustes do Sistema → Privacidade e Segurança → Automação.

Quando vários clientes do Codex compartilham um servidor, o dono do arquivo pode não identificar o terminal. Para ajudar o iTerm2 a distinguir as sessões, inclua o campo `thread-id` no título do Codex com `/title`. A alternativa por título exige uma única correspondência de ID em um painel que esteja executando o Codex. Não se usa o diretório como prova de qual aba selecionar.

A navegação exata em tmux, cmux, terminais integrados a IDEs, SSH ou sessões já encerradas não está implementada. A operação de retomada depende da CLI instalada e do histórico local.

## Dados e limites

Os leitores consultam os registros locais a cada dois segundos, em uma fila separada da interface. O acesso ao SQLite é somente leitura. O app não tem telemetria, cliente de rede, hooks instalados ou serviço externo de resumo.

- Codex usa os bancos locais em `~/.codex/` e, para históricos antigos, os últimos 512 KiB do arquivo de sessão.
- Claude usa os registros de `~/Library/Application Support/Claude/claude-code-sessions`, os processos em `~/.claude/sessions` e os últimos 256 KiB das transcrições principais em `~/.claude/projects`.
- O arquivo `~/Library/Application Support/SessionShelf/decisions.json` guarda identificadores, grupos, prioridades, etiquetas, marcações e um hash de revisão. As etiquetas ficam em texto simples neste Mac. Preferências de idioma, ordenação, posição, monitor e privacidade ficam em UserDefaults. Conversas e caminhos de projeto não são copiados para o arquivo de decisões.

Esses formatos internos podem mudar. O estado é inferido a partir dos registros disponíveis. Uma aprovação que existe apenas na memória do cliente pode não aparecer. Uma pergunta em texto comum pode aparecer como revisão. A fila não representa o histórico inteiro de chats comuns do Claude ou do ChatGPT, tarefas exclusivamente remotas ou diretórios de configuração personalizados.

Para remover, encerre o app e mova o pacote para a Lixeira. Para apagar também as marcações, remova a pasta de suporte do SessionShelf.
