#!/bin/sh
# Ponte Claude Code → My Terminal.
#
# O Claude Code roda este script a cada evento de hook, passando o evento
# (JSON) pela entrada padrão. O script repassa para o app em 127.0.0.1.
#
# Regra de ouro (fail-open): se algo der errado (app fechado, sem token,
# timeout), o script sai em silêncio com código 0, e o Claude Code segue
# normalmente, como se o hook não existisse.

DIR="${MY_TERMINAL_DIR:-$HOME/.my_terminal}"
PORT="${MY_TERMINAL_PORT:-47820}"

# A "senha" criada pelo app na primeira execução. Sem ela, nada a fazer.
TOKEN=$(cat "$DIR/token" 2>/dev/null) || exit 0
[ -n "$TOKEN" ] || exit 0

# --data-binary @-   manda a entrada padrão (o evento) como corpo, sem alterar
# --connect-timeout  app fechado → desiste quase na hora
# --max-time 2       nunca segura o Claude por mais de 2s
# -H "Expect:"       evita uma espera extra do curl em corpos grandes
# $PPID              o processo pai deste script é o `claude` (confirmado na Fase 0)
curl -s -o /dev/null \
  --connect-timeout 0.3 --max-time 2 \
  -X POST "http://127.0.0.1:$PORT/event" \
  -H "Content-Type: application/json" \
  -H "Expect:" \
  -H "X-MyTerminal-Token: $TOKEN" \
  -H "X-Claude-PID: $PPID" \
  --data-binary @- 2>/dev/null

exit 0
