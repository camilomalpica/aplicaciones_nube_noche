# Bitácora de integración · MercadoAndino v2 (A12)

**Estudiante:** Juan Camilo Malpica Silva · **Paquete:** P4 · **Acción:** A12

## Cómo levantar la plataforma completa

```bash
docker compose -f docker-compose.yml -f compose.obs.yaml up --build -d
docker compose ps
./scripts/e2e.sh
```

## Salida real de `scripts/e2e.sh`

```text
(Pega aquí la salida de ./scripts/e2e.sh al ejecutarlo en tu entorno)
```

## Problemas encontrados y soluciones

| Fecha | Síntoma | Causa | Solución | Acciones |
|---|---|---|---|---|
| 28 nov | Todos los servicios respondían `401` con token válido | Keycloak emitía `aud=account` por defecto | Se configuró el mapeador de audiencia `mercadoandino-api` en el realm | A08, A12 |
| 28 nov | Los datos de `ms-catalogo` se perdían al reiniciar el contenedor | Faltaba volumen persistente para SQLite | Se montó volumen `./data` y `CATALOGO_TIPO_REPOSITORIO=sql` | A01, A12 |
| 29 nov | Los contenedores fallaban al conectar a OTLP en `localhost:4317` | Cada contenedor tiene su propio namespace de red | Se inyectó `*_OTLP_ENDPOINT=http://otel-collector:4317` en Compose | A01-A06, A12 |
| 29 nov | `pytest` ejecutado desde la raíz fallaba por `tests/conftest.py` global | Cada microservicio tiene su propio entorno `uv` | Se ejecuta `uv run pytest -q` dentro de cada `servicios/ms-xxx/` | A01, A10 |
