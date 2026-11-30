# Hallazgos técnicos

- PostgreSQL guarda los pedidos y las claves de idempotencia.
- El volumen nombrado `pgdata` conserva estos datos entre `docker compose down`
  y `docker compose up` cuando no se usa `-v`.
- `docker compose down -v` elimina el volumen `pgdata`.
- Las réplicas comparten pedidos e idempotencia porque leen y escriben PostgreSQL.
- Billing mantiene las ventas y los comprobantes en memoria dentro de su proceso.
- Cocina mantiene sus pedidos en memoria dentro de su proceso.
- `OrderNotifications` mantiene los suscriptores WebSocket en memoria dentro de
  cada réplica de la API.
- El script `03-ws-replicas.py` envía `POST /ready` por el proxy y registra si
  el aviso `order_ready` llega al WebSocket.
- La reproducción Docker no pudo ejecutarse en este entorno porque el comando
  `docker` no está disponible.

## Contenedores

| Contenedor | Imagen | Red(es) | Puerto publicado | Volumen | Réplicas | Healthcheck | Reinicio |
|---|---|---|---|---|---|---|---|
| proxy | `nginxinc/nginx-unprivileged:1.27.5-alpine` | edge | `${PROXY_PORT:-8000}:8080` | plantilla nginx montada como solo lectura | 1 | depende de API saludable | `unless-stopped` |
| api | build local `docker/Dockerfile.api` | edge, internal | ninguno | ninguno propio | configurable con `API_REPLICAS` | `/health` | `unless-stopped` |
| db | `postgres:16.6-alpine3.20` | internal | ninguno | `pgdata:/var/lib/postgresql/data` e `init.sql` | 1 | `pg_isready` | `unless-stopped` |
| billing | build local `docker/Dockerfile.billing` | internal | ninguno | ninguno | 1 | canal gRPC listo | `unless-stopped` |
| kitchen | build local `docker/Dockerfile.kitchen` | internal | ninguno | ninguno | 1 | conexión TCP local | `unless-stopped` |

## Redes y volúmenes

- `edge` conecta el proxy con la API.
- `internal` está definida como red interna y conecta API, PostgreSQL, caja y cocina.
- `pgdata` es el volumen nombrado que persiste PostgreSQL.
- `db/init.sql` se monta en `/docker-entrypoint-initdb.d/init.sql` como archivo de solo lectura.

## Estado y escalado observado

- PostgreSQL guarda pedidos y claves de idempotencia.
- Billing guarda ventas y comprobantes en memoria del proceso.
- Cocina guarda pedidos internos en memoria del proceso.
- `OrderNotifications` guarda suscriptores WebSocket en memoria de cada proceso API.
- La API comparte pedidos e idempotencia mediante PostgreSQL.
- REST es el mecanismo HTTP expuesto por todas las réplicas API.
- gRPC mantiene estado de ventas en billing sin partición o replicación configurada.
- TCP mantiene estado de pedidos en cocina sin partición o replicación configurada.
- WebSocket mantiene la conexión y sus suscriptores en la réplica API que aceptó la conexión.

### Escalables tal como están

- API: sus pedidos e idempotencia usan PostgreSQL; las conexiones WebSocket permanecen locales al proceso.
- Proxy: puede enviar tráfico HTTP a varias réplicas API.

### No escalables tal como están

- Billing: las ventas y comprobantes están en memoria y no aparecen en PostgreSQL.
- Cocina: los pedidos están en memoria y no aparecen en PostgreSQL.
- Notificaciones WebSocket: los suscriptores están separados por proceso.

## Decisiones que debe tomar el equipo

- Cómo conectar las notificaciones WebSocket entre réplicas.
- Cómo persistir las ventas y comprobantes de billing.
- Cómo persistir o coordinar los pedidos de cocina entre réplicas.
- Cómo distribuir o limitar el tráfico gRPC y TCP.
- Cómo tratar los secretos y la generación del `.env`.
