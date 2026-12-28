#!/bin/sh
# Fase 0 (spike): grava cada evento de hook do Claude Code em JSONL.
# Nunca interfere no Claude Code: sem output e sempre exit 0.

LOG_DIR="${MY_TERMINAL_DIR:-$HOME/.my_terminal}"
LOG_FILE="$LOG_DIR/events.log"
mkdir -p "$LOG_DIR" 2>/dev/null

payload=$(cat | tr -d '\n')
[ -z "$payload" ] && payload='null'

ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
# Cadeia de processos: queremos descobrir qual deles é o `claude`.
p1=$PPID
p2=$(ps -o ppid= -p "$p1" 2>/dev/null | tr -d ' ')
c1=$(ps -o comm= -p "$p1" 2>/dev/null)
c2=$(ps -o comm= -p "$p2" 2>/dev/null)

printf '{"ts":"%s","ppid":%s,"ppid_cmd":"%s","pppid":%s,"pppid_cmd":"%s","event":%s}\n' \
  "$ts" "${p1:-0}" "$c1" "${p2:-0}" "$c2" "$payload" >> "$LOG_FILE" 2>/dev/null

exit 0
