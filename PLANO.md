# My Terminal: painel de controle de agentes

> Ferramenta pessoal para macOS que mostra e controla, ao vivo, o que os agentes do Claude Code estão fazendo em cada projeto.
>
> Status: **planejamento** · Última revisão: 2026-12-28

---

## 1. Objetivo

Ter **controle sobre as tarefas que os agentes estão executando**, sem ficar caçando janelas de terminal:

- **Ver:** quais projetos têm agentes rodando, a árvore de agentes e subagentes, o que cada um está fazendo agora e as mensagens de cada um.
- **Aprovar:** uma fila central de permissões ("agente X quer rodar `rm -rf dist/`") com aprovar, negar ou negar com motivo.
- **Intervir:** corrigir o rumo (negar com motivo, que volta pro Claude como feedback) e parar um agente.
- *(Futuro)* **Planejar:** fila de tarefas por projeto.

### Fora do escopo (por enquanto)

- **Chat próprio.** As conversas continuam no Claude Code normal, no terminal. A arquitetura permite adicionar o chat depois como mais uma aba (ver §9).
- Distribuir o app para outras pessoas.

---

## 2. Decisões

| Decisão | Escolha | Motivo |
|---|---|---|
| Plataforma | **App nativo macOS** (Swift + SwiftUI) | Uso pessoal, leve, integração com o sistema (notificações, menu bar) |
| Integração com Claude Code | **Hooks** (eventos locais) + leitura dos **transcripts** | Funciona com qualquer sessão `claude`, em qualquer terminal, sem mudar seu fluxo de uso |
| Chat | **Não** na v1 | Corta de 2 a 3 vezes o esforço e a manutenção |
| Comunicação hook → app | HTTP em `127.0.0.1` (só local) | Simples de testar com `curl`, sem dependências |
| Persistência | Arquivos JSON / SQLite local | Sem servidor, sem nuvem |

---

## 3. Custo zero 💰

| Item | Custo | Como |
|---|---|---|
| Modelo / IA | **R$ 0 extra** | O app **não chama a API**. Quem roda os agentes é o `claude` CLI já logado na sua assinatura. Sem API key e sem Agent SDK |
| Hooks, árvore, painel | R$ 0 | Só eventos locais, sem chamada ao modelo |
| Ferramentas de dev | R$ 0 | Xcode (gratuito), Swift, SwiftPM |
| Assinatura do app | R$ 0 | "Personal Team" gratuito do Xcode, para rodar no seu próprio Mac. **Não** precisa do Apple Developer Program (US$ 99/ano) |
| Bibliotecas | R$ 0 | Só open source (ex.: SwiftTerm, MIT) ou nenhuma |

> ⚠️ Regra do projeto: **nenhuma funcionalidade pode exigir API key ou serviço pago.** Se uma ideia precisar disso, ela fica fora.

---

## 4. Ambiente atual (verificado)

- macOS 26.6.2, Apple Silicon
- Swift 6.2.1 (Command Line Tools)
- Claude Code 2.1.352 (`/opt/homebrew/bin/claude`)
- **Falta:** o Xcode completo (instalar pela App Store, gratuito). Com só os Command Line Tools dá pra compilar, mas o Xcode facilita bastante gerar o `.app`, os previews do SwiftUI e a assinatura.

---

## 5. Arquitetura

```
 ┌───────────────────────────┐        ┌───────────────────────────┐
 │  Terminal (iTerm, etc.)   │        │  Terminal (outra janela)  │
 │  $ claude   (projeto A)   │        │  $ claude   (projeto B)   │
 └────────────┬──────────────┘        └────────────┬──────────────┘
              │ dispara hooks                      │
              ▼                                    ▼
      ┌──────────────────────────────────────────────────────┐
      │  ~/.my_terminal/hook.sh                               │
      │  lê o JSON do stdin → POST http://127.0.0.1:47820     │
      │  (se o app estiver fechado: sai em silêncio, exit 0)  │
      └───────────────────────────┬──────────────────────────┘
                                  ▼
 ┌────────────────────────────────────────────────────────────────┐
 │  MyTerminal.app                                                │
 │                                                                │
 │  Integração   EventServer (NWListener, localhost)              │
 │               TranscriptReader (~/.claude/projects/*.jsonl)    │
 │               HookInstaller (edita ~/.claude/settings.json)    │
 │                        │                                       │
 │  Core         EventParser → AgentGraph ← ProjectStore          │
 │                        │     PermissionQueue                   │
 │                        ▼                                       │
 │  UI (SwiftUI) Sidebar │ AgentTree/Timeline │ Detalhe │ Fila    │
 │               Notificações macOS · ícone na menu bar           │
 └────────────────────────────────────────────────────────────────┘
```

### 5.1 Eventos de hook usados

> ✅ **Confirmado na Fase 0** (Claude Code 2.1.352). Detalhes e payloads reais em [`docs/hook-payloads.md`](docs/hook-payloads.md). Resumo: `agent_id`/`agent_type` existem nas ações de subagentes, `PermissionRequest` aprova/nega de verdade, e o `$PPID` do hook é o processo `claude`.

| Evento | Para quê |
|---|---|
| `SessionStart` / `SessionEnd` | Sessão apareceu ou sumiu → projeto fica "ativo" ou "parado" |
| `UserPromptSubmit` | Início de uma tarefa (o pedido que você fez) |
| `PreToolUse` / `PostToolUse` | Timeline: qual ferramenta, com qual input e qual resultado. Chamadas da ferramenta de subagente (`Agent`/`Task`) criam nós na árvore |
| `SubagentStart` / `SubagentStop` | Abrir e fechar nós de subagente |
| `PermissionRequest` | **Fila de aprovação:** o hook espera a resposta do app (`allow` / `deny` + `message`) |
| `PostToolUseFailure` | Marcar falha de ferramenta (✗) |
| `Notification` | "Claude está esperando você" → notificação do macOS |
| `Stop` | Agente terminou o turno → status "ocioso" |

Campos em todo evento: `session_id`, `cwd`, `transcript_path`, `hook_event_name`, `prompt_id`, mais `tool_name`, `tool_input` e `tool_use_id` nas ferramentas. Ações feitas dentro de um subagente trazem `agent_id` e `agent_type`. O `PostToolUse` da ferramenta `Agent` traz `tool_response.agentId`, que liga o nó à chamada que o criou.

### 5.2 Fluxo de permissão (o hook "segura" a ação)

```
claude quer rodar Bash("rm -rf dist/")
   └─► hook.sh  ── POST /permission ──►  app mostra na fila + notificação
                                          você clica [Negar com motivo]
   ◄── resposta JSON (deny + "use npm run clean") ──┘
claude recebe o motivo como feedback e muda de abordagem
```

- **Timeout:** se você não responder em N segundos, o hook devolve "sem decisão" e o Claude Code mostra o prompt normal no terminal.
- **App fechado:** o `curl` falha, o hook sai com `exit 0` sem output e tudo funciona como hoje. **O app nunca pode travar o Claude Code.**

### 5.3 Modelo de dados

```swift
Project      { id, name, path, sessions: [Session], pinned }
Session      { id (session_id), projectPath, transcriptPath, pid?, startedAt,
               status: .running | .waitingPermission | .idle | .ended,
               rootAgent: AgentNode }
AgentNode    { id, kind ("main" | subagent_type), description,
               status, startedAt, endedAt?, children: [AgentNode],
               events: [AgentEvent], tasks: [TaskItem] }
AgentEvent   { id, time, type (prompt | toolCall | toolResult | message | notification),
               toolName?, summary, payloadRef }   // payload completo fica no disco
TaskItem     { content, status: .pending | .inProgress | .done }  // vindo da lista de tarefas do agente
Permission   { id, sessionId, agentId, toolName, input, requestedAt,
               decision?: .allow | .deny(reason) | .timeout }
```

A memória guarda resumos, e os payloads grandes ficam em disco ou são relidos do transcript sob demanda.

---

## 6. Protótipo das telas

### 6.1 Janela principal

```
┌─ My Terminal ───────────────────────────────────────────────────────────────────────┐
│ ┌─────────────────────┐ ┌──────────────────────────────────┐ ┌────────────────────┐ │
│ │ 🔍 Buscar projeto    │ │ my_terminal · sessão 14:02 · 12m │ │ Explore #2         │ │
│ │                     │ │ [Árvore] [Timeline]   ⏸  ⏹ Parar │ │ ● rodando · 1m40s  │ │
│ │ PROJETOS            │ │                                  │ │ "achar onde o auth │ │
│ │ ● my_terminal    2  │ │ ● Principal                      │ │  é validado"       │ │
│ │ ⚠ api-bot        1  │ │ │ "implementar login com OAuth"  │ │ ────────────────── │ │
│ │ ○ site              │ │ │                                │ │ 14:10 Grep "auth"  │ │
│ │ ○ scripts           │ │ ├─ ✓ Plan        2m · concluído  │ │       → 14 arquivos│ │
│ │                     │ │ ├─ ● Explore #2  rodando    ◄────┼─┤ 14:10 Read         │ │
│ │ ─────────────────── │ │ │   └─ Read src/auth/session.ts  │ │       src/auth/... │ │
│ │ AGENTES ATIVOS      │ │ └─ ◌ general-purpose  aguardando │ │ 14:11 Read         │ │
│ │ ● my_terminal       │ │                                  │ │       middleware.ts│ │
│ │   ├ Explore #2      │ │ TAREFAS DO AGENTE PRINCIPAL      │ │                    │ │
│ │   └ Principal       │ │ ✓ Mapear fluxo atual             │ │ TAREFAS  1/3 ✓     │ │
│ │ ⚠ api-bot           │ │ ● Criar endpoint /oauth/callback │ │                    │ │
│ │   └ aguarda você    │ │ ○ Escrever testes                │ │ [Ver transcript]   │ │
│ │                     │ │                                  │ │                    │ │
│ │ [+ Adicionar pasta] │ │                                  │ │                    │ │
│ └─────────────────────┘ └──────────────────────────────────┘ └────────────────────┘ │
│ ⚠ 1 permissão pendente · api-bot: Bash "rm -rf dist/"          [Ver fila ⌘P]        │
└─────────────────────────────────────────────────────────────────────────────────────┘
Legenda: ● rodando  ⚠ esperando você  ◌ ocioso  ✓ concluído  ○ sem sessão  ✗ erro
```

### 6.2 Fila de permissões (⌘P)

```
┌─ Permissões pendentes ─────────────────────────────────────────────┐
│ ⚠ api-bot · Principal · há 12s                                     │
│   Bash:  rm -rf dist/ && npm run build                             │
│   [✓ Aprovar]  [✗ Negar]  [✎ Negar com motivo…]   timeout em 48s   │
│ ──────────────────────────────────────────────────────────────────│
│ ⚠ my_terminal · general-purpose · há 3s                            │
│   Edit:  src/config/prod.ts  (+4 −1)                               │
│   [✓ Aprovar]  [✗ Negar]  [✎ Negar com motivo…]   timeout em 57s   │
└────────────────────────────────────────────────────────────────────┘

  Negar com motivo:
  ┌────────────────────────────────────────────────┐
  │ Não apaga o dist, usa `npm run clean`.         │
  └────────────────────────────────────────────────┘   [Enviar]
```

### 6.3 Timeline (alternativa à árvore)

```
14:02:10  Principal         💬 "implementar login com OAuth"
14:02:15  Principal         🧠 Agent(Plan) → "planejar mudança"
14:04:20  Plan              ✓ concluído (2m05s)
14:08:01  Principal         🧠 Agent(Explore) → "achar onde o auth é validado"
14:10:02  Explore #2        🔎 Grep "auth"                       14 arquivos
14:10:30  Explore #2        📄 Read src/auth/session.ts
14:11:12  api-bot/Principal ⚠ Permissão: Bash rm -rf dist/       aguardando
```

### 6.4 Menu bar

```
 ◉ 3  ▾
 ├ ● my_terminal   2 agentes
 ├ ⚠ api-bot       aguardando você
 ├──────────────
 ├ 1 permissão pendente…
 └ Abrir My Terminal   ⌘⇧T
```

---

## 7. Fases

### Fase 0: Spike de hooks ✅ concluída (2026-12-28)
**Objetivo:** descobrir exatamente o que os hooks entregam na versão instalada.
- [x] Hook "logger" (`hooks/logger.sh`) que grava cada evento em JSONL, carregado via `claude --settings hooks/spike-settings.json`
- [x] Rodar sessões reais com subagentes em paralelo e com permissões
- [x] Documentar os payloads reais em `docs/hook-payloads.md` (+ amostras em `MyTerminal/Resources/Samples/`)
- [x] Subagente por chamada: **sim** (`agent_id`) · PID: **sim** (`$PPID`) · permissão: **`PermissionRequest`**, aprovar/negar testado (`hooks/spike-decider.sh`)
- [ ] Pendente pra Fase 1 (precisa de sessão interativa): formato real de `TaskCreate`/`TaskUpdate` e do evento `Notification`

### Fase 1: Observador (2 a 4 dias)
- [ ] Projeto Xcode (SwiftUI, macOS 26) + `EventServer` em localhost
- [ ] `hook.sh` definitivo (curl, timeout curto, fail-open)
- [ ] `HookInstaller`: instala e remove os hooks em `~/.claude/settings.json` **com backup** e merge (sem apagar hooks existentes)
- [ ] `AgentGraph` montando sessões → árvore de agentes
- [ ] UI: sidebar de projetos + árvore + painel de detalhe, ao vivo

**Pronto quando:** abrir `claude` em 2 projetos no iTerm e ver ambos, com subagentes, atualizando no app.

### Fase 2: Controle (2 a 3 dias)
- [ ] Fila de permissões com aprovar / negar / negar com motivo + timeout
- [ ] Notificações do macOS (permissão pendente, agente terminou, agente esperando)
- [ ] Botão **Parar** (sinal pro PID da sessão, que vem do `$PPID` do hook; confirmado na Fase 0)
- [ ] Ícone na menu bar com o resumo

**Pronto quando:** dá pra aprovar ou negar uma ação de um agente sem tocar no terminal.

### Fase 3: Histórico e polimento (2 a 3 dias)
- [ ] `TranscriptReader`: abrir sessões antigas e ver a árvore e as mensagens completas
- [ ] Timeline com filtros (por agente, por ferramenta)
- [ ] Lista de tarefas de cada agente
- [ ] "Abrir projeto": abre o terminal na pasta, já com `claude`
- [ ] Atalhos de teclado, busca

### Fase 4: Opcionais (depois de usar no dia a dia)
- [ ] Aba de terminal embutida (SwiftTerm)
- [ ] Fila de tarefas por projeto ("Planejar")
- [ ] Regras automáticas ("sempre negar `rm -rf` fora de `build/`")
- [ ] Chat próprio via `claude -p --output-format stream-json` (continua no plano da assinatura, sem custo extra)

---

## 8. Estrutura de pastas (proposta)

```
my_terminal/
├── PLANO.md
├── docs/
│   └── hook-payloads.md        # saída da Fase 0
├── hooks/
│   ├── hook.sh                 # ponte hook → app
│   └── logger.sh               # spike da Fase 0
└── MyTerminal/                 # projeto Xcode
    ├── App/                    # MyTerminalApp, menu bar, janelas
    ├── Integration/            # EventServer, HookInstaller, TranscriptReader
    ├── Core/                   # EventParser, AgentGraph, ProjectStore, PermissionQueue
    ├── Models/                 # Project, Session, AgentNode, AgentEvent, Permission
    └── UI/                     # Sidebar, AgentTreeView, TimelineView, DetailView, PermissionsView
```

---

## 9. Riscos e cuidados

| Risco | Mitigação |
|---|---|
| Hook quebrar ou travar o Claude Code | Fail-open sempre: app fechado ou erro → `exit 0` sem output. Timeout curto nos eventos de observação |
| Hooks mudarem de formato em versões novas | Parser tolerante (campos opcionais), log de eventos desconhecidos, `docs/hook-payloads.md` atualizado |
| ~~Não dar pra atribuir ações ao subagente certo~~ | Resolvido na Fase 0: `agent_id` vem nos eventos |
| Sobrescrever o `settings.json` do usuário | Backup antes de editar, merge sem apagar hooks existentes, botão "desinstalar hooks" |
| Porta local acessível por outros processos | Escutar só em `127.0.0.1` + token aleatório gerado na instalação e enviado pelo hook |
| Performance | Hook em shell + curl (rápido), sem polling, só resumos em memória e lista "lazy" na UI |

---

## 10. Perguntas em aberto

- [ ] Nome do app (provisório: **My Terminal**)
- [ ] Você usa mais vários projetos em paralelo ou um projeto com muitos subagentes? (muda o destaque da sidebar)
- [ ] Timeout padrão da fila de permissões: 60s?
- [ ] Notificações: só pra permissão e "esperando você", ou também quando cada agente termina?
- [ ] Qual terminal o botão "Abrir projeto" deve usar: iTerm, Terminal.app ou outro?
