# Payloads de hooks: resultado da Fase 0

> Capturados em 2026-12-28 com **Claude Code 2.1.352**, via `hooks/logger.sh` + `hooks/spike-settings.json` (carregado com `claude --settings`, sem tocar no `~/.claude/settings.json`).
> Amostras reais: `MyTerminal/Resources/Samples/subagentes.jsonl` e `MyTerminal/Resources/Samples/permissoes.jsonl` (usadas nos testes). Cada linha tem o formato `{ts, ppid, ppid_cmd, pppid, pppid_cmd, event}`.

## Respostas às perguntas da Fase 0

| Pergunta | Resposta | Status |
|---|---|---|
| Dá pra saber **qual subagente** fez cada chamada? | **Sim.** `PreToolUse`/`PostToolUse` feitos dentro de um subagente trazem `agent_id` e `agent_type`. Sem esses campos, a chamada é do agente principal | ✅ confirmado |
| Dá pra ligar o subagente à chamada `Agent` que o criou? | **Sim.** O `PostToolUse` da ferramenta `Agent` traz `tool_response.agentId`. Durante a execução, o `SubagentStart` vem logo depois do `PreToolUse(Agent)` correspondente (vínculo provisório pela ordem, confirmado no `PostToolUse`) | ✅ confirmado |
| O hook consegue o **PID** do `claude`? | **Sim.** `$PPID` do script é o processo `claude` (`ppid_cmd = "claude"`) | ✅ confirmado |
| Qual evento usar pra **fila de permissão**? | **`PermissionRequest`.** Só dispara quando o Claude Code ia pedir permissão (não em toda ferramenta) e **funciona até em modo headless** | ✅ confirmado |
| O hook consegue **aprovar/negar**? | **Sim.** `allow` executou o comando; `deny` + `message` bloqueou, e o Claude **seguiu a instrução** do motivo | ✅ confirmado |
| Lista de tarefas | Ferramentas `TaskCreate`/`TaskUpdate`/`TaskList` (e `TodoWrite`, com `todos[{content,status,activeForm}]`) existem, mas **não estão disponíveis em `-p`** | ⚠️ validar numa sessão interativa (Fase 1) |
| `Notification` ("esperando você") | Não dispara em headless | ⚠️ validar numa sessão interativa (Fase 1) |

## Eventos e campos

Campos comuns: `session_id`, `transcript_path`, `cwd`, `hook_event_name`, `prompt_id` (agrupa tudo que veio de um mesmo pedido seu).
Em quase todos os eventos: `model`, `effort`, `permission_mode`, `context_window`.

| Evento | Campos específicos | Uso no app |
|---|---|---|
| `SessionStart` | `source` (`startup`, …) | Sessão nova → projeto "ativo" (por `cwd`) |
| `SessionEnd` | `reason` | Sessão encerrada |
| `UserPromptSubmit` | `prompt`, `permission_mode` | Início de uma tarefa (título do nó raiz/turno) |
| `PreToolUse` | `tool_name`, `tool_input`, `tool_use_id`, [`agent_id`, `agent_type`] | Timeline: "fazendo X agora" |
| `PostToolUse` | + `tool_response`, `duration_ms` | Resultado, duração; em `Agent`: `agentId`, `totalTokens`, `totalDurationMs`, `toolStats`, `status` |
| `PostToolUseFailure` | + `error`, `is_interrupt` | Marcar falha (✗) |
| `PermissionRequest` | `tool_name`, `tool_input`, `permission_suggestions` (**sem** `tool_use_id`) | Fila de aprovação; vincular ao `PreToolUse` imediatamente anterior da mesma sessão |
| `SubagentStart` | `agent_id`, `agent_type` | Criar nó na árvore |
| `SubagentStop` | `agent_id`, `agent_type`, `agent_transcript_path`, `last_assistant_message` | Fechar nó; mensagens completas no transcript do subagente |
| `Stop` | `last_assistant_message`, `background_tasks`, `session_crons` | Agente principal terminou o turno → "ocioso" |
| `PermissionDenied`, `PreCompact`, `TaskCompleted` | não disparados nos testes | — |

### Exemplo de sequência (2 subagentes em paralelo)

```
SessionStart
UserPromptSubmit
PreToolUse   Agent  toolu_A                      ← principal lança subagente 1
SubagentStart       agent a0a8… (Explore)
PreToolUse   Agent  toolu_C                      ← principal lança subagente 2
SubagentStart       agent a9da… (Explore)
PreToolUse   Read   agent a0a8…                  ← ações intercaladas, cada uma com agent_id
PreToolUse   Bash   agent a9da…
…
SubagentStop        agent a9da…  agent_transcript_path=…/subagents/agent-a9da….jsonl
PostToolUse  Agent  toolu_C → tool_response.agentId = a9da…
SubagentStop        agent a0a8…
PostToolUse  Agent  toolu_A → tool_response.agentId = a0a8…
Stop
SessionEnd
```

## Resposta do hook `PermissionRequest`

```json
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"motivo que volta pro Claude"}}}
```

Sem output → o Claude Code segue o fluxo normal (prompt no terminal). Esse é o comportamento **fail-open** quando o app está fechado.

## Transcripts

- Sessão: `~/.claude/projects/<cwd com / trocado por ->/<session_id>.jsonl` (`transcript_path`)
- Subagente: `~/.claude/projects/<…>/<session_id>/subagents/agent-<agent_id>.jsonl` (`agent_transcript_path`)

## Impacto no plano

- A árvore pode ser montada **só com hooks**: o plano B via transcript fica só pra histórico.
- Pra parar um agente, dá pra usar o PID vindo do hook (o `$PPID`).
- A permissão usa `PermissionRequest` e não `PreToolUse`: menos ruído, porque só chega o que realmente precisa de decisão.
