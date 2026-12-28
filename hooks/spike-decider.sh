#!/bin/sh
# Fase 0 (spike): testa se um hook PermissionRequest consegue aprovar/negar.
# Aprova comandos com "touch"; nega comandos com "rm" com um motivo.
payload=$(cat)
cmd=$(printf '%s' "$payload" | /usr/bin/jq -r '.tool_input.command // ""')

case "$cmd" in
  *touch*)
    echo '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ;;
  *rm\ *)
    echo '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Negado pelo My Terminal: não apague arquivos, mova para a pasta lixo/ com mv."}}}' ;;
esac
exit 0
