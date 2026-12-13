#!/usr/bin/env bash
# Captura las salidas reales de las 8 pruebas en /tmp/ev para el README.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=/tmp/ev
mkdir -p "$OUT"
P="http://localhost:8010"

{ echo '$ docker compose ps'; docker compose ps; } > "$OUT/01.txt" 2>&1

{
  echo '$ curl -i http://localhost:8010/'
  curl -si "$P/" | sed -e '/^Date:/d' -e '/^Keep-Alive:/d'
  echo
  echo '$ for i in $(seq 1 6); do curl -s http://localhost:8010/ | jq -c "{hostname, visitas}"; done'
  for i in $(seq 1 6); do
    curl -s "$P/" | jq -c '{hostname, visitas}'
  done
} > "$OUT/02.txt" 2>&1

{
  echo '$ docker compose ps api --format "table {{.Name}}\t{{.Status}}"'
  docker compose ps api --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}'
  echo
  echo '$ docker stop examen-final-arquitectura-api-2'
  docker stop examen-final-arquitectura-api-2
  echo
  echo '$ docker compose ps api --format "table {{.Name}}\t{{.Status}}"   # quedan 2 replicas'
  docker compose ps api --format 'table {{.Name}}\t{{.Status}}'
  echo
  echo '$ for i in $(seq 1 6); do curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8010/; done'
  for i in $(seq 1 6); do curl -s -o /dev/null -w 'HTTP %{http_code}\n' "$P/"; done
  echo
  echo '$ curl -s http://localhost:8010/ | jq -c "{hostname, visitas}"'
  curl -s "$P/" | jq -c '{hostname, visitas}'
  echo
  echo '$ docker compose start api'
  docker compose start api
} > "$OUT/03.txt" 2>&1

sleep 12
{
  echo '$ docker compose stop api'
  docker compose stop api
  echo
  echo '$ curl -i http://localhost:8010/'
  curl -si "$P/" | sed -e '/^Date:/d' -e '/^Keep-Alive:/d'
  echo
  echo '$ docker compose ps api'
  docker compose ps api
  echo
  echo '$ docker compose start api   # se recupera el servicio'
  docker compose start api
} > "$OUT/04.txt" 2>&1

sleep 15
{
  echo '$ docker compose exec cliente ping -c 2 redis'
  docker compose exec -T cliente sh -c 'ping -c 2 -W 2 redis' || true
  echo
  echo '$ docker compose exec cliente curl -s -o /dev/null -w "HTTP %{http_code}\n" http://proxy/'
  docker compose exec -T cliente sh -c "curl -s -o /dev/null -w 'HTTP %{http_code}\\n' http://proxy/"
  echo
  echo '$ docker compose exec cliente ip -4 -o addr show scope global'
  docker compose exec -T cliente ip -4 -o addr show scope global
  echo
  echo '$ docker compose exec cliente getent hosts redis   # no existe en la DMZ'
  docker compose exec -T cliente sh -c 'getent hosts redis || echo "redis no existe en la red dmz"'
} > "$OUT/05.txt" 2>&1

{
  echo '$ docker compose exec api id'
  docker compose exec -T api id
  echo
  echo '$ docker compose exec api sh -c "id -u"'
  docker compose exec -T api sh -c 'id -u'
  echo
  echo '$ docker compose exec api sh -c "whoami"'
  docker compose exec -T api sh -c 'whoami'
} > "$OUT/06.txt" 2>&1

{
  echo '$ ./scripts/carga.sh 20 60 &'
  echo '$ docker stats --no-stream $(docker compose ps -q api)'
  echo
  docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}' $(docker compose ps -q api)
  echo
  echo '$ docker inspect --format "{{.Name}} cpus={{.HostConfig.NanoCpus}} memoria={{.HostConfig.Memory}}" $(docker compose ps -q api)'
  docker inspect --format '{{.Name}} cpus={{.HostConfig.NanoCpus}} memoria={{.HostConfig.Memory}}' $(docker compose ps -q api)
  echo
  echo '# 500000000 nanocpus = 0.5 CPU | 268435456 bytes = 256 MiB'
} > "$OUT/07.txt" 2>&1

{
  echo '$ grep -n REDIS_PASSWORD compose.yaml'
  grep -n 'REDIS_PASSWORD' compose.yaml
  echo
  echo '$ grep -q "^REDIS_PASSWORD=" .env && echo "definida en .env (valor oculto)"'
  grep -q '^REDIS_PASSWORD=' .env && echo 'definida en .env (valor oculto)'
  echo
  echo '$ docker compose config | grep REDIS_PASSWORD | sed "s/=.*/=<oculto>/"'
  docker compose config | grep -E '^ +REDIS_PASSWORD:' | sed -E 's/(REDIS_PASSWORD: ).*/\1<oculto>/' | sort -u
  echo
  echo '$ cat .gitignore | grep env'
  grep -n 'env' .gitignore
  echo
  echo '$ test -f .env && echo ".env existe en disco pero git lo ignora:" && git check-ignore -v .env'
  test -f .env && echo '.env existe en disco pero git lo ignora:'
  git check-ignore -v .env || true
} > "$OUT/08.txt" 2>&1

echo "Evidencias capturadas en $OUT:"
wc -l "$OUT"/*.txt
