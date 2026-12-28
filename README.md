# My Terminal

App nativo de macOS (Swift + SwiftUI) que funciona como **painel de controle dos agentes do Claude Code**. Você continua usando o `claude` no terminal, como sempre, e o app mostra ao vivo o que cada agente e subagente está fazendo, em cada projeto. Ele não tem chat próprio: só observa.

![Visão geral: dois subagentes rodando ao mesmo tempo, um deles selecionado](docs/images/visao-geral.png)

*Uma sessão ao vivo: o agente principal lançou dois subagentes `Explore`. O selecionado (borda rosa) aparece na coluna do meio, que mostra o que ele está lendo agora.*

**Custo zero.** O app nunca chama a API da Anthropic, não usa API key e não depende de nenhum serviço pago. Ele só escuta eventos locais (hooks) que o próprio Claude Code dispara. Qualquer funcionalidade que precise de algo pago fica de fora (ver `PLANO.md`, seção 3).

---

## Como funciona

```
 Terminal: $ claude                (qualquer projeto, qualquer terminal)
     │  a cada evento (SessionStart, PreToolUse, SubagentStart, Stop, ...)
     ▼
 hooks/hook.sh
     │  lê o token de ~/.my_terminal/token
     │  curl POST http://127.0.0.1:47820/event   (cabeçalho X-MyTerminal-Token)
     │  app fechado? sai em silêncio com exit 0  (fail-open)
     ▼
 EventServer            (Network.framework, só em 127.0.0.1, confere o token)
     ▼
 HookEvent              (o JSON do hook vira um struct Swift)
     ▼
 AgentGraph             (Projeto → Sessão → Agente principal → Subagentes → Atividades)
     ▼
 AppModel (@Observable) → telas SwiftUI redesenham sozinhas
```

### A janela (3 colunas)

| Coluna | Arquivo | O que mostra |
|---|---|---|
| Esquerda | `SidebarView` | Projetos (nome da pasta em destaque e, embaixo, o caminho com `~`), agentes ativos e, no rodapé, o estado do servidor e quantos eventos chegaram |
| Meio | `AgentPanelView` | O agente selecionado: **AGORA** (o que está fazendo), **ARQUIVOS** (o que ele criou ou editou, com +N −M linhas) e **ANTES** (o que já fez), em frases simples |
| Direita | `SessionView` | A sessão em três abas: **Diagrama** (cards ligados por linhas, tracejadas e animadas quando o agente está rodando, com zoom), **Timeline** e **Eventos** (crus, para depurar) |

Clicar num card do diagrama abre aquele agente na coluna do meio. Os subagentes aparecem com o nome da tarefa que receberam (a `description` da chamada `Agent`); o tipo (`Explore`, `general-purpose`...) vira uma etiqueta ao lado. Sem descrição, o nome é "tipo #número".

![Painel do agente: AGORA, ARQUIVOS e ANTES](docs/images/painel-agente.png)

*O subagente "Escrever o README do projeto" terminou. Em ARQUIVOS aparece o `README.md` que ele escreveu (+20 linhas); em ANTES, o que ele fez em ordem.*

#### Ver o que o agente escreveu ou mudou

Clicando num arquivo (ou em "ver arquivo" / "ver mudanças"), abre uma janela (sheet) com o conteúdo:

- **Write** (arquivo criado ou reescrito): o texto inteiro, com números de linha. Se for Markdown, dá para alternar entre **Formatado** e **Texto**.
- **Edit / MultiEdit**: o diff, com linhas removidas em vermelho (−) e adicionadas em verde (+). Os números de linha são do trecho trocado, porque o hook não manda o arquivo inteiro.

Botões: **Copiar**, **Mostrar no Finder** e **Fechar**. Cada texto guardado tem limite de 200 KB (acima disso é cortado e marcado com uma tesoura).

![Sheet "ver arquivo" com o README formatado](docs/images/ver-arquivo.png)

*O README escrito pelo subagente, no modo Formatado.*

![Sheet "ver mudanças" com o diff de src/app.js](docs/images/diff.png)

*A edição que o agente principal fez em `src/app.js`: três linhas novas, em verde.*

#### Quando o agente espera você

![Projeto aguardando permissão](docs/images/aguarda-voce.png)

*O agente pediu permissão para rodar um comando: o projeto ganha o ⚠ e o "aguarda você" na sidebar, e o AGORA mostra o comando. Por enquanto você aprova no terminal; aprovar pelo app é a Fase 2.*

Menu **Demonstração**:
- **Reproduzir sessões de exemplo** (⇧⌘D): reproduz devagar as três sessões reais gravadas em `MyTerminal/Resources/Samples/` (subagentes, permissões e arquivos).
- **Limpar tudo** (⇧⌘⌫): apaga tudo o que foi recebido.

Fechar a janela **encerra o app** (enquanto não existe o ícone na menu bar).

---

## Requisitos

- macOS 26 ou mais novo (o deployment target é 26.0)
- Xcode (gratuito, App Store); o projeto foi criado no Xcode 27
- Claude Code CLI (`claude`) instalado e logado
- Assinatura: o "Personal Team" gratuito do Xcode basta. Não precisa do Apple Developer Program.

---

## Como rodar

1. Abra `MyTerminal.xcodeproj` no Xcode.
2. Aperte **⌘R**.
3. Para ver algo sem precisar do Claude Code: menu **Demonstração → Reproduzir sessões de exemplo** (⇧⌘D).

Na primeira execução o app cria `~/.my_terminal/token` e liga o servidor na porta 47820. O rodapé da coluna da esquerda mostra se o servidor está no ar.

---

## Como conectar ao Claude Code

> A instalação global (nos seus `~/.claude/settings.json`) **ainda não existe**: é a etapa 7 da Fase 1. Por enquanto, os hooks são carregados só na sessão em que você pedir, sem tocar nas suas configurações.

Com o app aberto, em outro terminal:

```sh
cd ~/Documents/my_terminal          # ou a pasta do projeto que você quer observar
claude --settings ~/Documents/my_terminal/hooks/dev-settings.json
```

Para continuar uma conversa que já existia:

```sh
claude --settings ~/Documents/my_terminal/hooks/dev-settings.json --resume <id-da-sessão>
```

O `hooks/dev-settings.json` registra o `hook.sh` em todos os eventos que o app usa: `SessionStart`, `SessionEnd`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `PermissionRequest`, `PermissionDenied`, `Notification`, `SubagentStart`, `SubagentStop` e `Stop`.

**Atenção:** o `dev-settings.json` aponta para o `hook.sh` por **caminho absoluto**. Se você mover o projeto de pasta, atualize esse caminho.

Variáveis opcionais do `hook.sh` (para testes):

| Variável | Padrão | Para quê |
|---|---|---|
| `MY_TERMINAL_DIR` | `~/.my_terminal` | Onde procurar o token |
| `MY_TERMINAL_PORT` | `47820` | Porta para onde mandar o evento (o app sempre escuta na 47820) |

---

## Testes

- No Xcode: **⌘U**
- No terminal:

```sh
xcodebuild -project MyTerminal.xcodeproj -scheme MyTerminal test
```

Os testes usam o framework **Swift Testing** (`@Test`, `#expect`) e as sessões reais gravadas. Quando o app roda dentro dos testes, ele **não** abre a porta 47820 (pode estar em uso pelo app de verdade); os testes do servidor sobem um servidor próprio numa porta livre.

---

## Estrutura de pastas

```
my_terminal/
├── README.md
├── PLANO.md
├── docs/
├── hooks/
├── MyTerminal.xcodeproj/
├── MyTerminal/
│   ├── MyTerminalApp.swift
│   ├── Core/
│   ├── Integration/
│   ├── Models/
│   ├── UI/
│   ├── Resources/Samples/
│   └── Assets.xcassets/
└── MyTerminalTests/
```

### Documentação

| Arquivo | Para quê |
|---|---|
| `PLANO.md` | O plano completo: objetivo, decisões, arquitetura, protótipos de tela, fases, riscos |
| `docs/hook-payloads.md` | O que cada hook do Claude Code entrega de verdade (resultado da Fase 0) |

### `hooks/`

| Arquivo | Para quê |
|---|---|
| `hook.sh` | A ponte Claude Code → app: lê o evento da entrada padrão e manda via `curl` (fail-open) |
| `dev-settings.json` | Configuração de hooks para testar com `claude --settings` |
| `logger.sh` | Spike da Fase 0: grava cada evento em `~/.my_terminal/events.log` (JSONL) |
| `spike-settings.json` | Configuração de hooks da Fase 0 (usa o `logger.sh`) |
| `spike-decider.sh` | Spike da Fase 0: provou que um hook `PermissionRequest` consegue aprovar/negar |

### `MyTerminal/` (o app)

| Arquivo | Para quê |
|---|---|
| `MyTerminalApp.swift` | Ponto de entrada (`@main`): cria a janela e o menu Demonstração, liga o servidor; o `AppDelegate` faz fechar a janela encerrar o app |
| **Core/** | |
| `AgentGraph.swift` | O coração: recebe eventos (`apply`) e monta Projeto → Sessão → Agentes → Atividades, incluindo os arquivos que cada agente mudou. Não sabe nada de rede nem de tela, por isso é fácil de testar |
| `AppModel.swift` | Estado que a interface observa (`@Observable`): servidor, grafo, eventos recentes, seleção, a sheet aberta (`presentedFile`) e a demonstração |
| `LineDiff.swift` | Diff por linhas entre dois textos (função pura, usa o `CollectionDifference` do Swift) |
| `SampleSessions.swift` | Lê as sessões gravadas em `Resources/Samples` (demonstração e testes) |
| `ScreenshotMode.swift` | Só em DEBUG: gera os prints do README (ver "Prints do README") |
| **Integration/** | |
| `EventServer.swift` | Servidor HTTP local (`NWListener`) em 127.0.0.1:47820. Rotas: `POST /event`, `POST /permission` (por enquanto responde 204, "sem decisão") e `GET /health` |
| `HTTPRequest.swift` | Leitor HTTP mínimo (função pura) e a resposta HTTP |
| `AuthToken.swift` | Cria/lê o token em `~/.my_terminal/token` (permissão 600) e compara sem vazar tempo |
| **Models/** | |
| `FileChange.swift` | O que um agente escreveu (`Write`) ou trocou (`Edit`/`MultiEdit`) num arquivo, com contagem de linhas e limite de tamanho |
| `HookEvent.swift` | O evento de hook decodificado; tolerante (campo estranho vira `nil`, evento novo vira `.unknown`) |
| `JSONValue.swift` | Representa qualquer JSON (usado em `tool_input` e `tool_response`) |
| `ReceivedEvent.swift` | Evento + hora de chegada + PID do `claude` (cabeçalho `X-Claude-PID`) |
| **UI/** | |
| `MainView.swift` | A janela em três colunas (`NavigationSplitView`) |
| `SidebarView.swift` | Coluna da esquerda: projetos, agentes ativos, rodapé do servidor |
| `AgentPanelView.swift` | Coluna do meio: AGORA, ARQUIVOS e ANTES do agente selecionado |
| `FileChangeView.swift` | A sheet "ver arquivo" / "ver mudanças" (cabeçalho, Copiar, Finder) e o texto com números de linha |
| `MarkdownView.swift` | Mostra Markdown formatado (títulos, listas, código, tabelas) |
| `DiffView.swift` | Mostra o diff em vermelho e verde |
| `SessionView.swift` | Coluna da direita: cabeçalho da sessão e as abas Diagrama, Timeline, Eventos |
| `AgentGraphView.swift` | O diagrama: cards, linhas animadas, fundo pontilhado, zoom |
| `GraphLayout.swift` | Calcula a posição de cada card (duas passadas na árvore) |
| `Style.swift` | Ícones, cores, frases simples ("Lendo"/"Leu"), formatos de duração |
| **Resources/Samples/** | |
| `subagentes.jsonl` | Sessão real com 2 subagentes `Explore` em paralelo |
| `permissoes.jsonl` | Sessão real com pedidos de permissão |
| `arquivos.jsonl` | Sessão real em que um subagente escreve um README (`Write`) e o principal edita `src/app.js` (`Edit`) |
| `Assets.xcassets/` | Ícone do app e cor de destaque |

### `MyTerminalTests/`

| Arquivo | O que testa |
|---|---|
| `HookEventTests.swift` | Decodificação dos eventos reais e robustez (evento desconhecido, tipo errado) |
| `AgentGraphTests.swift` | Montagem da árvore: subagentes no pai certo, estados ao vivo, permissão, app aberto no meio da sessão |
| `GraphLayoutTests.swift` | Posição dos cards (sem sobreposição, filhos abaixo do pai) e as frases simples |
| `FileChangeTests.swift` | Write/Edit/MultiEdit guardados, texto grande cortado, lista de arquivos por agente, diff e nomes dos subagentes |
| `HTTPRequestTests.swift` | Leitor HTTP (pedido em pedaços, corpo grande demais) e o `AuthToken` |
| `EventServerTests.swift` | Integração: sobe o servidor de verdade e conversa por TCP |
| `MyTerminalTests.swift` | Estado geral do app (mensagem amigável de porta ocupada) |

---

## Prints do README

As imagens em `docs/images/` são geradas pelo próprio app, num modo de captura que só existe em DEBUG (`MyTerminal/Core/ScreenshotMode.swift`). Nesse modo o app **não liga o servidor** (não briga pela porta 47820 com o app que você está usando), monta cada cena aplicando as gravações de `Resources/Samples`, salva um PNG da própria janela e fecha sozinho. Não precisa de permissão de gravação de tela.

```sh
cd ~/Documents/my_terminal
xcodebuild -project MyTerminal.xcodeproj -scheme MyTerminal -derivedDataPath /tmp/mt-dd build
/tmp/mt-dd/Build/Products/Debug/MyTerminal.app/Contents/MacOS/MyTerminal -screenshots /tmp/mt-prints
cp /tmp/mt-prints/*.png docs/images/
```

- A pasta de saída tem que ficar **fora** de `~/Documents`: se o app tentar gravar lá, o macOS pede permissão e o app trava esperando.
- No macOS 26 a sidebar fica dentro de um "vidro" (Liquid Glass) que essa técnica de captura não sabe desenhar. O modo de captura desenha no lugar dela uma cópia da mesma `SidebarView`, com os mesmos dados, e desenha os três botões da janela à mão. Por isso o fundo da sidebar nos prints é cinza liso, sem a transparência do app de verdade.

---

## Segurança

| Cuidado | Como |
|---|---|
| Só o seu Mac fala com o app | O servidor escuta apenas em `127.0.0.1` |
| Outros programas do Mac não podem mandar eventos falsos | Todo `POST` precisa do cabeçalho `X-MyTerminal-Token` com o token de 64 caracteres |
| O token não fica exposto | `~/.my_terminal` com permissão 700 e `token` com permissão 600 (só o seu usuário lê) |
| O app nunca trava o Claude Code | `hook.sh` é **fail-open**: sem token, app fechado ou timeout (máx. 2s) → `exit 0` em silêncio |
| Pedidos malformados ou enormes | Corpo limitado a 8 MB, cabeçalho a 16 KB, conexão fechada após 5s |

O app roda sem App Sandbox (`ENABLE_APP_SANDBOX = NO`), porque precisa ler `~/.my_terminal` e, no futuro, `~/.claude`.

---

## Status e próximos passos

- **Fase 0** (spike de hooks): concluída.
- **Fase 1** (observador): em andamento. Feitos: projeto Xcode, `EventServer`, `AgentGraph`, interface (incluindo ver arquivos escritos e diffs), e o `hook.sh` (em teste via `--settings`).
- **Pendente na Fase 1:**
  - Etapa 7: instalador de hooks no `~/.claude/settings.json`, com backup e merge
  - Etapa 8: teste real, incluindo o formato de `TaskCreate`/`TodoWrite` e do evento `Notification`
  - Limite de memória: hoje cada agente guarda até 500 atividades e o app guarda os 200 eventos crus mais recentes, mas sessões encerradas antigas nunca saem da memória e os eventos crus carregam o `tool_response` inteiro
- **Fase 2** (controle): fila de permissões com aprovar/negar, notificações do macOS, botão Parar, ícone na menu bar.

Detalhes em [`PLANO.md`](PLANO.md).

---

## Problemas comuns

| Sintoma | Causa | O que fazer |
|---|---|---|
| Rodapé diz "A porta 47820 já está em uso" | Outra cópia do My Terminal está aberta (ex.: uma rodando pelo Xcode e outra aberta à mão) | Encerre a outra cópia (botão direito no ícone do Dock → Encerrar) e abra de novo |
| O `claude` roda, mas nada aparece no app | O app está fechado (os hooks não fazem nada, de propósito) ou o `claude` foi aberto sem `--settings hooks/dev-settings.json` | Abra o app **antes** e use o comando da seção "Como conectar" |
| Nada aparece mesmo com tudo aberto | `~/.my_terminal/token` não existe ou o caminho do `hook.sh` no `dev-settings.json` está errado | Abra o app uma vez (ele cria o token) e confira o caminho absoluto no `dev-settings.json` |
| Fechei a janela e o app sumiu | Comportamento esperado: fechar a janela encerra o app | Abra de novo (⌘R no Xcode) |
