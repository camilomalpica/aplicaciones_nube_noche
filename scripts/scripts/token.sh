#!/usr/bin/env bash
# Obtiene un token de Keycloak para probar con curl.
#   scripts/token.sh cliente      -> usuario ana.cliente   (compras)
#   scripts/token.sh operador     -> usuario omar.operador (catalogo e inventario)
#   scripts/token.sh admin        -> usuario admin.mercado (todo)
#   scripts/token.sh servicio svc-pedidos SECRETO   -> credenciales de cliente (servicio a servicio)
# Uso tipico:   export T=$(scripts/token.sh cliente)   y luego   curl -H "Authorization: Bearer $T" ...
# Variables: KEYCLOAK_URL (defecto http://localhost:8090), REALM (defecto mercadoandino)
# Las contrasenas de PRUEBA viven en la variable PASS_<PERFIL> de su .env (NUNCA en el repositorio).
set -euo pipefail
KC="${KEYCLOAK_URL:-http://localhost:8090}"
REALM="${REALM:-mercadoandino}"
URL="$KC/realms/$REALM/protocol/openid-connect/token"
perfil="${1:?uso: token.sh cliente|operador|admin|servicio}"

if [ "$perfil" = "servicio" ]; then
  cid="${2:?falta client_id}"; secreto="${3:?falta el secreto}"
  curl -s -X POST "$URL" -d grant_type=client_credentials \
       -d client_id="$cid" --data-urlencode client_secret="$secreto" | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])'
  exit 0
fi

case "$perfil" in
  cliente)  usuario="ana.cliente";   var="PASS_CLIENTE" ;;
  operador) usuario="omar.operador"; var="PASS_OPERADOR" ;;
  admin)    usuario="admin.mercado"; var="PASS_ADMIN" ;;
  *) echo "perfil desconocido: $perfil" >&2; exit 2 ;;
esac
clave="${!var:?defina $var en su .env (no se versiona)}"
# Flujo de contrasena SOLO para pruebas locales del curso (en produccion: codigo + PKCE).
curl -s -X POST "$URL" -d grant_type=password -d client_id=cliente-pruebas \
     -d username="$usuario" --data-urlencode password="$clave" -d scope=openid \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])'
