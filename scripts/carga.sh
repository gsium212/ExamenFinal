#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Genera carga contra el proxy para observar el limite de CPU y memoria
# de las replicas en `docker stats`.
# Uso:  ./scripts/carga.sh [segundos] [peticiones_paralelas]
# ---------------------------------------------------------------------------
set -uo pipefail
cd "$(dirname "$0")/.."

SEGUNDOS="${1:-20}"
PARALELAS="${2:-20}"
PROXY="http://localhost:${PROXY_PORT:-8010}/"

echo "Generando carga durante ${SEGUNDOS}s con ${PARALELAS} clientes en paralelo..."
FIN=$(( $(date +%s) + SEGUNDOS ))
for _ in $(seq 1 "$PARALELAS"); do
  (
    while [ "$(date +%s)" -lt "$FIN" ]; do
      curl -s -o /dev/null "$PROXY"
    done
  ) &
done
wait
echo "Carga terminada."
