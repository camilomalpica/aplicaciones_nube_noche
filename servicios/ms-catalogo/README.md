# ms-catalogo · MercadoAndino v2

**Estudiante:** Juan Camilo Malpica Silva · **Acción:** A01 · **Puerto:** 8001

## Cómo ejecutarlo
```bash
uv sync
uv run pytest -q
uv run uvicorn app.main:app --port 8001
```

## Ámbitos de seguridad

| Ámbito | Rutas que protege | Qué pasa sin él |
|---|---|---|
| (público) | `GET /api/v1/productos`, `GET /api/v1/productos/{sku}`, `/health/live`, `/health/ready` | Acceso libre |
| `catalogo:escribir` | `POST`, `PUT`, `PATCH` de productos | `403 Forbidden` |
| `catalogo:eliminar` | `DELETE` (borrado lógico) y `POST .../restauracion` | `403 Forbidden` |

Sin cabecera `Authorization: Bearer` -> `401 Unauthorized` con `WWW-Authenticate: Bearer`.

## Persistencia y Resiliencia
- Repositorio SQL (`SQLModel` + `SQLite`) detrás del `Protocol` `RepositorioCatalogo`, seleccionable con `CATALOGO_TIPO_REPOSITORIO=sql|memoria`.
- Borrado lógico (`activo=false`): el SKU sigue reservado (`409 Conflict` al recrear) y se recupera con `POST /api/v1/productos/{sku}/restauracion`.
- Mamparo (`asyncio.Semaphore`) en escrituras (`CATALOGO_MAMPARO_MAX_CONCURRENTES`): responde `503` con `Retry-After: 1` al saturarse.
- Consul consulta `/health/ready` (`SELECT 1`).

## Observabilidad y SLI / SLO
- Registros JSON (`structlog`) con `request_id`, `trace_id`, `span_id` y censura de datos personales (Ley 1581 de 2012).
- Trazas OTLP (`BatchSpanProcessor`) con tramo manual `catalogo.crear`.
- Métricas (`/metrics`): `catalogo_productos_creados_total`, `catalogo_consulta_duracion_segundos`, `catalogo_productos_activos`.

| SLI | SLO (30 días) | Presupuesto de error |
|---|---|---|
| Proporción de peticiones sin 5xx | 99,5 % | (1 - 0,995) x 43 200 = **216 min** |
| Latencia p95 de lecturas | < 300 ms | - |

## Tabla de fallos (qué ve el cliente)

| Situación | Código | Detalle |
|---|---|---|
| Sin token o token inválido | `401` | `WWW-Authenticate: Bearer` |
| Token sin ámbito requerido | `403` | `{"detail": "Se requiere el ambito ..."}` |
| Producto no encontrado o inactivo | `404` | `{"detail": "El producto con SKU ..."}` |
| SKU duplicado o producto ya activo | `409` | `{"detail": "..."}` |
| `PATCH` vacío o `precio_min > precio_max` | `422` | `{"detail": "..."}` |
| Mamparo lleno | `503` | `Retry-After: 1` |
