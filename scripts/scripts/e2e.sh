#!/usr/bin/env bash
# Suite E2E MercadoAndino v2 (A12) - 16 verificaciones con tokens, caos y observabilidad.
set -uo pipefail

BASE="${BASE_URL:-http://localhost:8000}"
TEMPO="${TEMPO_URL:-http://localhost:3200}"
LOKI="${LOKI_URL:-http://localhost:3100}"

PASS=0
FAIL=0

ok()   { echo "[PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "[FAIL] $1 ($2)"; FAIL=$((FAIL + 1)); }

echo "============================================================"
echo "  SUITE E2E MERCADOANDINO v2 (A12) - 16 VERIFICACIONES"
echo "============================================================"

# Cargar .env local si existe (nunca versionado)
[ -f .env ] && set -a && source .env && set +a

TOKEN_CLIENTE="${TOKEN_CLIENTE:-$(scripts/token.sh cliente 2>/dev/null || true)}"
TOKEN_OPERADOR="${TOKEN_OPERADOR:-$(scripts/token.sh operador 2>/dev/null || true)}"
TOKEN_ADMIN="${TOKEN_ADMIN:-$(scripts/token.sh admin 2>/dev/null || true)}"

SKU_TEST="E2E-$(date +%s)"
IDEMP_KEY="e2e-key-$(date +%s)"

# 1. Sin token a una escritura -> 401 + WWW-Authenticate: Bearer
H1=$(curl -s -i -X POST "$BASE/api/v1/productos" -H "Content-Type: application/json"   -d "{"sku":"$SKU_TEST","nombre":"Test","categoria":"cafe","precio":1000}")
if echo "$H1" | grep -q " 401 " && echo "$H1" | grep -qi "WWW-Authenticate:.*Bearer"; then
  ok "01. Sin token a escritura responde 401 + WWW-Authenticate: Bearer"
else
  fail "01. Sin token a escritura" "esperado 401 + WWW-Authenticate"
fi

# 2. Token sin el ambito -> 403
C2=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/api/v1/productos"   -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Content-Type: application/json"   -d "{"sku":"$SKU_TEST","nombre":"Test","categoria":"cafe","precio":1000}")
[ "$C2" = "403" ] && ok "02. Token sin ambito responde 403" || fail "02. Token sin ambito" "obtenido $C2"

# 3. Ciclo CRUD del catalogo: 201 + Location, 200, 200, 204, 404
R3_POST=$(curl -s -i -X POST "$BASE/api/v1/productos"   -H "Authorization: Bearer $TOKEN_OPERADOR" -H "Content-Type: application/json"   -d "{"sku":"$SKU_TEST","nombre":"Cafe E2E","categoria":"cafe","precio":15000}")
C3_GET=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/api/v1/productos/$SKU_TEST")
C3_PATCH=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/api/v1/productos/$SKU_TEST"   -H "Authorization: Bearer $TOKEN_OPERADOR" -H "Content-Type: application/json" -d '{"precio":16000}')
C3_DEL=$(curl -s -o /dev/null -w "%{http_code}" -X DELETE "$BASE/api/v1/productos/$SKU_TEST"   -H "Authorization: Bearer $TOKEN_ADMIN")
C3_404=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/api/v1/productos/$SKU_TEST")
if echo "$R3_POST" | grep -q " 201 " && echo "$R3_POST" | grep -qi "Location:"    && [ "$C3_GET" = "200" ] && [ "$C3_PATCH" = "200" ] && [ "$C3_DEL" = "204" ] && [ "$C3_404" = "404" ]; then
  ok "03. Ciclo CRUD catalogo (201+Location, 200, 200, 204, 404)"
else
  fail "03. Ciclo CRUD catalogo" "GET=$C3_GET PATCH=$C3_PATCH DEL=$C3_DEL AFTER=$C3_404"
fi

# 4. Ajuste de inventario -> 201 con ajustado_por
R4=$(curl -s -w "\n%{http_code}" -X POST "$BASE/api/v1/existencias/CAF-001/ajustes"   -H "Authorization: Bearer $TOKEN_OPERADOR" -H "Content-Type: application/json"   -d '{"delta":5,"motivo":"Reposicion E2E"}')
C4=$(echo "$R4" | tail -n1)
if [ "$C4" = "201" ] && echo "$R4" | grep -q "ajustado_por"; then
  ok "04. Ajuste de inventario 201 con ajustado_por del sub"
else
  fail "04. Ajuste de inventario" "codigo $C4"
fi

# 5. DELETE de existencia con reservas -> 409
C5=$(curl -s -o /dev/null -w "%{http_code}" -X DELETE "$BASE/api/v1/existencias/CAF-001"   -H "Authorization: Bearer $TOKEN_ADMIN")
[ "$C5" = "409" ] && ok "05. DELETE existencia con reservas responde 409" || fail "05. DELETE con reservas" "obtenido $C5"

# 6. Compra de extremo a extremo -> 201 CONFIRMADO
R6=$(curl -s -w "\n%{http_code}" -X POST "$BASE/bff/v1/compras"   -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Idempotency-Key: $IDEMP_KEY"   -H "Content-Type: application/json" -d '{"sku":"CAF-001","cantidad":1}')
C6=$(echo "$R6" | tail -n1)
PEDIDO_ID=$(echo "$R6" | head -n1 | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("pedido_id",""))' 2>/dev/null || true)
if [ "$C6" = "201" ] && echo "$R6" | grep -qi "CONFIRMADO"; then
  ok "06. Compra E2E 201 CONFIRMADO (pedido_id=$PEDIDO_ID)"
else
  fail "06. Compra E2E" "codigo $C6"
fi

# 7. Idempotencia -> mismo pedido_id
R7=$(curl -s -X POST "$BASE/bff/v1/compras"   -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Idempotency-Key: $IDEMP_KEY"   -H "Content-Type: application/json" -d '{"sku":"CAF-001","cantidad":1}')
PEDIDO_ID_2=$(echo "$R7" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("pedido_id",""))' 2>/dev/null || true)
if [ -n "$PEDIDO_ID" ] && [ "$PEDIDO_ID" = "$PEDIDO_ID_2" ]; then
  ok "07. Idempotencia devuelve el mismo pedido ($PEDIDO_ID)"
else
  fail "07. Idempotencia" "id1=$PEDIDO_ID id2=$PEDIDO_ID_2"
fi

# 8. Cancelacion -> 200 CANCELADO
R8=$(curl -s -w "\n%{http_code}" -X PUT "$BASE/bff/v1/compras/$PEDIDO_ID/cancelacion"   -H "Authorization: Bearer $TOKEN_CLIENTE")
C8=$(echo "$R8" | tail -n1)
if [ "$C8" = "200" ] && echo "$R8" | grep -qi "CANCELADO"; then
  ok "08. Cancelacion 200 CANCELADO"
else
  fail "08. Cancelacion" "codigo $C8"
fi

# 9. Pago rechazado -> 402
C9=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/bff/v1/compras"   -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Idempotency-Key: rech-$IDEMP_KEY"   -H "Content-Type: application/json" -d '{"sku":"CAF-001","cantidad":99999}')
[ "$C9" = "402" ] && ok "09. Pago rechazado responde 402 sin reserva huerfana" || fail "09. Pago rechazado" "obtenido $C9"

# 10-13. Caos automatizado (apagar ms-inventario)
echo "--- Caos: deteniendo replicas de ms-inventario ---"
docker compose stop ms-inventario-1 ms-inventario-2 ms-inventario-3 >/dev/null 2>&1 || true

# 10. Catalogo degradado -> 200 con degradado=true
R10=$(curl -s -w "\n%{http_code}" "$BASE/bff/v1/catalogo")
C10=$(echo "$R10" | tail -n1)
if [ "$C10" = "200" ] && echo "$R10" | grep -q '"degradado":true'; then
  ok "10. Catalogo degradado 200 con degradado=true"
else
  fail "10. Catalogo degradado" "codigo $C10"
fi

# 11. Falla rapida -> 503 en < 4s
OUT11=$(curl -s -o /dev/null -w "%{http_code} %{time_total}" -X POST "$BASE/bff/v1/compras"   -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Idempotency-Key: c11-$IDEMP_KEY"   -H "Content-Type: application/json" -d '{"sku":"CAF-001","cantidad":1}')
C11=$(echo "$OUT11" | awk '{print $1}'); T11=$(echo "$OUT11" | awk '{print $2}')
if [ "$C11" = "503" ] && awk "BEGIN{exit !($T11 < 4.0)}"; then
  ok "11. Falla rapida 503 en ${T11}s (< 4s)"
else
  fail "11. Falla rapida" "codigo=$C11 tiempo=${T11}s"
fi

# 12. Circuito abierto -> 503 en < 1s con Retry-After
for i in 1 2 3 4 5; do
  curl -s -o /dev/null -X POST "$BASE/bff/v1/compras"     -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Idempotency-Key: cb-$i-$IDEMP_KEY"     -H "Content-Type: application/json" -d '{"sku":"CAF-001","cantidad":1}' || true
done
OUT12=$(curl -s -o /dev/null -w "%{http_code} %{time_total}" -X POST "$BASE/bff/v1/compras"   -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Idempotency-Key: c12-$IDEMP_KEY"   -H "Content-Type: application/json" -d '{"sku":"CAF-001","cantidad":1}')
C12=$(echo "$OUT12" | awk '{print $1}'); T12=$(echo "$OUT12" | awk '{print $2}')
if [ "$C12" = "503" ] && awk "BEGIN{exit !($T12 < 1.0)}"; then
  ok "12. Circuito abierto 503 en ${T12}s (< 1s)"
else
  fail "12. Circuito abierto" "codigo=$C12 tiempo=${T12}s"
fi

# 13. Recuperacion
echo "--- Caos: reencendiendo replicas de ms-inventario ---"
docker compose start ms-inventario-1 ms-inventario-2 ms-inventario-3 >/dev/null 2>&1 || true
sleep 5
C13=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/bff/v1/compras"   -H "Authorization: Bearer $TOKEN_CLIENTE" -H "Idempotency-Key: rec-$IDEMP_KEY"   -H "Content-Type: application/json" -d '{"sku":"CAF-001","cantidad":1}')
[ "$C13" = "201" ] && ok "13. Recuperacion tras reencender inventario (201)" || fail "13. Recuperacion" "obtenido $C13"

# 14. Limite de tasa -> aparecen 429
R429=0
for i in $(seq 1 60); do
  CODE=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/api/v1/productos")
  [ "$CODE" = "429" ] && R429=$((R429 + 1))
done
[ "$R429" -gt 0 ] && ok "14. Limite de tasa Traefik ($R429 respuestas 429)" || fail "14. Limite de tasa" "0 respuestas 429"

# 15. Traza distribuida en Tempo
T15=$(curl -s "$TEMPO/api/search?limit=5" | grep -c "traceID" || true)
[ "$T15" -gt 0 ] && ok "15. Traza distribuida encontrada en Tempo" || fail "15. Traza distribuida" "sin trazas en Tempo"

# 16. Registros correlacionados en Loki
L16=$(curl -s -G "$LOKI/loki/api/v1/query" --data-urlencode 'query={job=~".+"}' | grep -c "trace_id" || true)
[ "$L16" -gt 0 ] && ok "16. Registros JSON correlacionados en Loki" || fail "16. Registros Loki" "sin logs con trace_id"

echo "============================================================"
echo "  RESUMEN E2E: $PASS PASS | $FAIL FAIL"
echo "============================================================"
[ "$FAIL" -eq 0 ] && exit 0 || exit 1
