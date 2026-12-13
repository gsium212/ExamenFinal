# Examen final del tercer parcial — Arquitectura de Computadoras

Aplicación segmentada, escalable y monitoreada con Docker Compose: **nginx** como proxy
inverso y balanceador, **3 réplicas de una API Flask** con usuario sin privilegios,
**Redis** aislado en una red interna, **Uptime Kuma** como monitor y **netshoot** como
cliente de pruebas.

| Campo | Detalle |
|---|---|
| Asignatura | Arquitectura de Computadoras |
| Trabajo | Individual (grupo de 1 integrante) |
| Grupo | **1** → `N = 1` (proxy `8010`, Uptime Kuma `3011`, subredes `172.1.x`) |
| Entrega | 13/12/2026 |
| Repositorio | <https://github.com/gsium212/ExamenFinal> |
| Video | **[PENDIENTE: pegar aquí el enlace de YouTube / Drive]** |

## Integrantes

| Nombre | Carné | Participación |
|---|---|---|
| Gustavo Siu Márquez | 200710510076 | Desarrollo, despliegue, pruebas y documentación |

## 1. Arquitectura

```mermaid
flowchart LR
    subgraph HOST["Host / Internet"]
        U["Cliente externo<br/>curl, navegador"]
    end

    subgraph DMZ["Red dmz (bridge) — 172.1.20.0/24"]
        P["proxy<br/>nginx:1.27-alpine<br/>:8010 → 80"]
        M["monitor<br/>uptime-kuma<br/>:3011 → 3001"]
        C["cliente<br/>nicolaka/netshoot"]
    end

    subgraph INT["Red interna (internal: true) — 172.1.10.0/24"]
        A1["api-1<br/>Flask + Gunicorn"]
        A2["api-2<br/>Flask + Gunicorn"]
        A3["api-3<br/>Flask + Gunicorn"]
        R[("redis<br/>redis:7-alpine<br/>:6379")]
    end

    U -->|"HTTP :8010"| P
    U -->|"HTTP :3011"| M
    P -->|"balanceo round-robin<br/>api:5000"| A1
    P --> A2
    P --> A3
    A1 -->|"INCR visitas"| R
    A2 --> R
    A3 --> R
    M -.->|"healthcheck HTTP"| P
    C -.->|"pruebas de red"| P
    C -.->|"sin ruta a la red interna"| R
```

**Idea clave:** el único camino desde la DMZ hacia los datos pasa por el proxy. La red
`interna` está declarada con `internal: true`, por lo que **no tiene salida a Internet** y
solo los contenedores `api` y `redis` están conectados a ella. El contenedor `cliente`
vive únicamente en la DMZ: puede hablar con `proxy`, pero no con `redis`.

### Servicios

| Servicio | Imagen | Redes | Puertos publicados | Notas |
|---|---|---|---|---|
| `proxy` | `nginx:1.27-alpine` | `dmz`, `interna` | `8010:80` | Único acceso a la API; balancea con `upstream` |
| `api` | propia (`api/Dockerfile`) | `interna` | ninguno (`expose 5000`) | 3 réplicas, `USER 10001`, `HEALTHCHECK`, 0.5 CPU / 256 MiB |
| `redis` | `redis:7-alpine` | `interna` | ninguno | `--requirepass` leído de `.env`, volumen `redis-data` |
| `monitor` | `louislam/uptime-kuma:1` | `dmz` | `3011:3001` | Monitorea `http://proxy/` cada 20 s |
| `cliente` | `nicolaka/netshoot` | `dmz` | ninguno | `sleep infinity` para pruebas con `exec` |

### Puertos y direcciones (N = 1)

| Recurso | Valor |
|---|---|
| Proxy | `http://localhost:8010` → 80 |
| Uptime Kuma | `http://localhost:3011` → 3001 |
| Subred DMZ | `172.1.20.0/24` |
| Subred interna | `172.1.10.0/24` |
| Réplicas | `api-1`, `api-2`, `api-3` |

Si el número de grupo fuera otro, basta cambiar `PROXY_PORT`, `MONITOR_PORT`,
`DMZ_SUBNET` e `INTERNA_SUBNET` en el `.env`; nada está escrito a mano en `compose.yaml`.

## 2. Cómo levantar el proyecto desde cero

Requisitos: Docker Engine 24+ con el plugin `docker compose` y `curl`.

```bash
git clone https://github.com/gsium212/ExamenFinal.git
cd ExamenFinal

# 1) Crear el archivo de variables (nunca se sube al repositorio)
cp .env.example .env
#    Editar .env y cambiar REDIS_PASSWORD por una contraseña propia.

# 2) Construir y levantar todo (deploy.replicas: 3 crea las 3 réplicas)
docker compose up -d --build

#    Alternativa explícita, también soportada:
# docker compose up -d --build --scale api=3

# 3) Comprobar el estado
docker compose ps
curl -i http://localhost:8010/
```

Panel de monitoreo: <http://localhost:3011> — usuario **`admin`**, contraseña
**`ExamenFinal2026!`** (cuenta creada en la primera ejecución; cámbiala si publicas el
stack fuera de tu equipo).

Comandos útiles:

```bash
./scripts/pruebas.sh          # ejecuta y muestra las 8 pruebas de la rúbrica
./scripts/carga.sh 20 80      # 20 s de carga con 80 clientes en paralelo
docker compose logs -f proxy  # ver a qué réplica fue cada petición
docker compose down           # apagar (conserva volúmenes)
docker compose down -v        # apagar y borrar datos de Redis y Kuma
```

## 3. Decisiones de diseño

- **Imagen propia y segura.** `python:3.12-slim`, usuario/grupo `appuser` (UID/GID
  `10001`), sin shell de login, `HEALTHCHECK` contra `/health` usando solo la librería
  estándar (no se instala `curl`).
- **Aislamiento real.** `internal: true` en la red interna: Redis no tiene ruta a
  Internet ni puertos publicados y solo es alcanzable desde las réplicas de la API.
- **Escalamiento horizontal.** `deploy.replicas: 3` y `expose: 5000`; no hay
  `container_name` en `api` para permitir varias instancias. El proxy resuelve el nombre
  `api` por el DNS interno de Docker y reparte con el algoritmo round-robin por defecto,
  con `max_fails`/`fail_timeout` y `proxy_next_upstream` para reintentar en otra réplica.
- **Alta disponibilidad.** Si una réplica deja de responder, nginx descarta esa IP y
  reintenta la petición en otra; el usuario no ve errores. Si **todas** las réplicas
  están caídas, nginx responde `502 Bad Gateway` (los errores de gateway 502/503/504 se
  unifican en un JSON 502 para que el contrato de error sea estable).
- **Secretos.** La contraseña de Redis solo existe en `.env`, que está en `.gitignore`.
  `compose.yaml` únicamente interpola `${REDIS_PASSWORD:?…}`; el repositorio incluye
  `.env.example` con un valor de relleno.
- **Persistencia y monitoreo.** Volúmenes `redis-data` y `uptime-kuma`; el monitor queda
  en la DMZ y comprueba el proxy cada 20 s.

## 4. Evidencias de las pruebas

Todas las capturas se generaron a partir de la salida real de los comandos en este
entorno (Docker 29 / Compose 5.8). Los textos completos están en
[`evidencias/`](evidencias/) como imágenes y el script que las reproduce es
[`scripts/pruebas.sh`](scripts/pruebas.sh).

### Prueba 1 — Servicios en ejecución

```bash
docker compose ps
```

![Servicios en ejecución](evidencias/01-servicios.png)

Se observan **tres réplicas `api` en estado `healthy`** y solo dos servicios con puertos
publicados: `proxy` (`8010`) y `monitor` (`3011`). `api`, `redis` y `cliente` no exponen
puertos al host, lo que reduce la superficie de ataque. Concepto: *segmentación y mínimo
privilegio de red*; el escalamiento es horizontal (N réplicas idénticas detrás de un
balanceador).

### Prueba 2 — Balanceo de carga

```bash
curl -i http://localhost:8010/     # una vez, para ver cabeceras y JSON
for i in $(seq 1 6); do curl -s http://localhost:8010/; done
```

![Balanceo de carga](evidencias/02-balanceo.png)

Las seis peticiones devuelven `200` y **alternan entre los hostnames `efc17ff00ac1`,
`004c1fc765dd` y `12a36062e1ce`** (las tres réplicas), mientras el campo `visitas`
aumenta de forma consecutiva (`10599` → `10604`). El contador es compartido porque las
tres réplicas escriben en el mismo Redis con `INCR` (operación atómica): es el ejemplo
clásico de **paralelismo con estado centralizado** y de *stateless API*.

### Prueba 3 — Alta disponibilidad

```bash
docker stop examen-final-arquitectura-api-2
docker compose ps api          # quedan api-1 y api-3
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8010/   # x6
```

![Alta disponibilidad](evidencias/03-alta-disponibilidad.png)

Con una réplica detenida el servicio **sigue respondiendo `200`**: nginx reintenta en las
réplicas sanas (`proxy_next_upstream`) y el contador sigue subiendo. Solo se aprecia, como
mucho, un ligero aumento de latencia en la primera petición que coincide con la caída.
Concepto: **alta disponibilidad** y tolerancia a fallos mediante redundancia activa.

### Prueba 4 — Caída total de la API

```bash
docker compose stop api
curl -i http://localhost:8010/
```

![Caída total de la API](evidencias/04-caida-total.png)

Con las tres réplicas detenidas, nginx ya no puede abrir ninguna conexión al puerto `5000`
y devuelve **`502 Bad Gateway`** con un JSON explicativo. El proxy sigue vivo (es otro
contenedor), pero no tiene *upstreams* disponibles: el fallo se propaga como error de
gateway y no como caída del proxy. Concepto: **dependencias entre capas** y diferencia
entre "el proxy está caído" y "el backend está caído".

### Prueba 5 — Aislamiento de red

```bash
docker compose exec cliente ping -c 2 redis
docker compose exec cliente curl -s -o /dev/null -w '%{http_code}\n' http://proxy/
docker compose exec cliente ip -4 -o addr show scope global
```

![Aislamiento de red](evidencias/05-aislamiento.png)

Desde `cliente` (solo DMZ, IP `172.1.20.4`) el nombre `redis` **no resuelve** y no hay
ruta hacia `172.1.10.0/24`; en cambio `http://proxy/` responde `200`. Es la aplicación
práctica de **DMZ + red interna**: el contenedor de pruebas no puede alcanzar la base de
datos aunque conozca su nombre. `redis` tampoco publica puertos al host.

### Prueba 6 — Usuario sin privilegios

```bash
docker compose exec api id
docker compose exec api sh -c 'id -u'
```

![Usuario sin privilegios](evidencias/06-usuario-sin-privilegios.png)

El proceso corre como `uid=10001(appuser)`, **distinto de 0**. El `Dockerfile` crea el
usuario sin home ni shell y hace `USER 10001:10001` antes del `CMD`. Si un atacante
comprometiera la API, no tendría privilegios de root dentro del contenedor. Concepto:
**seguridad por mínimo privilegio** y endurecimiento de imágenes.

### Prueba 7 — Límites de recursos y monitoreo

```bash
./scripts/carga.sh 20 80 &
docker stats --no-stream $(docker compose ps -q api)
docker inspect --format '{{.Name}} cpus={{.HostConfig.NanoCpus}} memoria={{.HostConfig.Memory}}' \
  $(docker compose ps -q api)
```

![Límites de recursos](evidencias/07-limites-recursos.png)

![Panel de Uptime Kuma](evidencias/07-uptime-kuma.png)

Cada réplica muestra `62 MiB / 256MiB` de memoria y un consumo de CPU por debajo del
límite de `0.5` CPU (`500000000` nanocpus); el `inspect` confirma `268435456` bytes =
256 MiB. Bajo carga el uso sube, pero el kernel aplica el límite del cgroup y evita que
una réplica consume todos los recursos del host. En paralelo, **Uptime Kuma muestra el
monitor del proxy en verde (100 %, Up, 200 - OK)**, con latencias de milisegundos.
Concepto: **límites de recursos (cgroups)** y **monitoreo de disponibilidad**.

### Prueba 8 — Secretos con `.env`

```bash
grep -n REDIS_PASSWORD compose.yaml     # solo referencias a la variable
docker compose config                   # resuelve el valor desde .env
git check-ignore -v .env                # el .env está ignorado por git
```

![Secretos](evidencias/08-secretos.png)

`compose.yaml` **no contiene la contraseña**: usa `${REDIS_PASSWORD:?…}`, de modo que
Compose falla si la variable no está definida. El valor real vive en `.env` (permisos
`600`, excluido por `.gitignore`) y el repositorio solo publica `.env.example`. Concepto:
**gestión de secretos** y separación entre configuración y código (12-factor).

## 5. ¿IaaS, PaaS o SaaS?

Si este mismo despliegue se montara en una VM de la nube (por ejemplo, una instancia
EC2, Droplets o Compute Engine con Docker instalado), sería **IaaS (Infrastructure as a
Service)**.

Justificación: el proveedor solo entrega la infraestructura (máquina virtual, red,
almacenamiento y sistema operativo); nosotros instalamos Docker, escribimos el
`Dockerfile` y el `compose.yaml`, gestionamos redes, volúmenes, réplicas, balanceo,
secretos, actualizaciones y monitoreo. No delegamos la plataforma ni la aplicación.

No sería PaaS porque un PaaS (App Engine, Heroku, Render) administraría el runtime, el
escalado y el balanceador por nosotros; aquí todo eso lo configuramos nosotros. Tampoco
sería SaaS, ya que SaaS implica consumir una aplicación terminada ajena, y esta API es
software propio.

## 6. Estructura del repositorio

```
ExamenFinal/
├── api/
│   ├── Dockerfile          # imagen propia, USER 10001, HEALTHCHECK
│   ├── app.py              # rutas / y /health, contador en Redis
│   └── requirements.txt    # Flask, Gunicorn, redis-py
├── nginx/
│   └── nginx.conf          # upstream, balanceo y reintentos
├── scripts/
│   ├── pruebas.sh          # las 8 pruebas de la rúbrica
│   ├── carga.sh            # generador de carga para docker stats
│   └── capturar_evidencias.sh
├── evidencias/             # capturas de las 8 pruebas
├── compose.yaml
├── .env.example            # plantilla (el .env real está ignorado)
└── README.md
```

## 7. Solución de problemas

| Síntoma | Causa probable | Solución |
|---|---|---|
| `Debes definir REDIS_PASSWORD en el archivo .env` | No existe `.env` | `cp .env.example .env` y editar la contraseña |
| `502` con las réplicas arriba | El proxy arrancó antes que la API | `docker compose restart proxy` |
| `docker compose ps` muestra 1 sola API | Se usó `--scale` sin `deploy.replicas` | `docker compose up -d --scale api=3` |
| El panel de Kuma no muestra estado | Aún no llegó el primer heartbeat | Esperar 20 s y recargar |
| Puerto `8010` ocupado | Otro servicio en el host | Cambiar `PROXY_PORT` en `.env` |

---

**Video de demostración:** _pendiente de enlace_ (2–3 minutos, con las 3 réplicas, el
balanceo, la alta disponibilidad, el 502, el aislamiento, el usuario sin privilegios,
`docker stats` y el panel de Uptime Kuma).
