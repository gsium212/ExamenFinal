#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Pruebas obligatorias de la práctica final.
# Uso:  ./scripts/pruebas.sh
# Requiere: docker, docker compose y curl. El stack debe estar arriba.
# ---------------------------------------------------------------------------
set -uo pipefail
cd "$(dirname "$0")/.."

PROXY="http://localhost:${PROXY_PORT:-8010}"

hr() { printf '\n\033[1;36m===== %s =====\033[0m\n' "$1"; }

hr "PRUEBA 1: servicios en ejecución"
docker compose ps

hr "PRUEBA 2: balanceo de carga (6 peticiones seguidas al proxy)"
for i in $(seq 1 6); do
  printf 'Petición %d -> ' "$i"
  curl -s -o /tmp/visita.json -w 'HTTP %{http_code}  ' "$PROXY/"
  cat /tmp/visita.json
  echo
done

hr "PRUEBA 3: alta disponibilidad (se detiene la réplica api-2)"
docker stop examen-final-arquitectura-api-2 >/dev/null
echo "api-2 detenida; se repiten 4 peticiones (el servicio sigue en 200):"
for i in $(seq 1 4); do
  printf 'Petición %d -> ' "$i"
  curl -s -o /tmp/visita.json -w 'HTTP %{http_code}  ' "$PROXY/"
  cat /tmp/visita.json
  echo
done
docker compose start api >/dev/null
echo "api-2 levantada de nuevo."

hr "PRUEBA 4: caída total de la API (docker compose stop api)"
docker compose stop api >/dev/null
echo "Se espera 1 s y se consulta de nuevo el proxy..."
sleep 1
curl -s -o /tmp/error.html -w 'HTTP %{http_code}\n' "$PROXY/"
grep -o '<title>[^<]*</title>' /tmp/error.html
echo "Explicación: nginx ya no tiene ninguna réplica viva a la que conectarse"
echo "en el puerto 5000, por eso responde 502 Bad Gateway."
docker compose start api >/dev/null
echo "API levantada de nuevo; esperando healthchecks..."
sleep 15

hr "PRUEBA 5: aislamiento de red desde el contenedor cliente (solo DMZ)"
echo "--- ping a redis (no comparte la red interna: no debe responder) ---"
docker compose exec -T cliente sh -c 'ping -c 2 -W 2 redis' || true
echo "--- curl al proxy (misma DMZ: debe responder 200) ---"
docker compose exec -T cliente sh -c "curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://proxy/"
echo "--- interfaces del cliente (solo 172.1.20.x, red dmz) ---"
docker compose exec -T cliente ip -4 -o addr show scope global

hr "PRUEBA 6: usuario sin privilegios dentro de la API"
docker compose exec -T api id
docker compose exec -T api sh -c 'echo "UID efectivo: $(id -u)"'

hr "PRUEBA 7: límites de recursos (0.5 CPU / 256 MiB por réplica)"
docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}' \
  $(docker compose ps --format '{{.Name}}' api)

hr "PRUEBA 8: secretos: la contraseña viene del .env, no del compose.yaml"
echo "--- compose.yaml solo referencia la variable (sin valor) ---"
grep -n 'REDIS_PASSWORD' compose.yaml
echo "--- .env real (ignorado por git): la variable existe ---"
grep -q '^REDIS_PASSWORD=' .env && echo "REDIS_PASSWORD definida en .env (valor no mostrado)"
echo "--- docker compose config resuelve la variable desde el .env ---"
docker compose config | grep -E '^ +REDIS_PASSWORD:' | sed -E 's/(REDIS_PASSWORD: ).*/\1<valor leído del .env>/' | sort -u
echo "--- .gitignore excluye .env ---"
grep -n '^\.env' .gitignore
