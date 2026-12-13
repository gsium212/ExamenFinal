"""
API de la práctica final de Arquitectura de Computadoras.

Expone dos rutas:

  GET /        -> JSON con el hostname de la réplica y el contador de visitas
                  almacenado en Redis (clave VISITS_KEY).
  GET /health  -> 200 OK mientras el proceso Flask esté vivo.

Toda la configuración llega por variables de entorno para no escribir
credenciales dentro de la imagen ni del repositorio.
"""

import os
import socket

import redis
from flask import Flask, jsonify

app = Flask(__name__)

# ---------------------------------------------------------------------------
# Configuración (12-factor: todo por variables de entorno)
# ---------------------------------------------------------------------------
REDIS_HOST = os.getenv("REDIS_HOST", "redis")
REDIS_PORT = int(os.getenv("REDIS_PORT", "6379"))
REDIS_DB = int(os.getenv("REDIS_DB", "0"))
REDIS_PASSWORD = os.getenv("REDIS_PASSWORD")
VISITS_KEY = os.getenv("VISITS_KEY", "contador_visitas")

# Hostname del contenedor: cambia en cada réplica (api-1, api-2, api-3...).
HOSTNAME = socket.gethostname()

redis_client = redis.Redis(
    host=REDIS_HOST,
    port=REDIS_PORT,
    db=REDIS_DB,
    password=REDIS_PASSWORD,
    decode_responses=True,
    socket_timeout=2,
    socket_connect_timeout=2,
)


@app.get("/")
def index():
    """Incrementa y devuelve el contador de visitas guardado en Redis."""
    visits = None
    redis_status = "error"
    try:
        visits = redis_client.incr(VISITS_KEY)
        redis_status = "ok"
    except redis.RedisError as exc:  # Redis caído o contraseña incorrecta
        app.logger.warning("No se pudo contactar a Redis: %s", exc)

    return jsonify(
        {
            "servicio": "api-flask-visitas",
            "mensaje": "Hola desde la API detras del proxy nginx",
            "hostname": HOSTNAME,
            "visitas": visits,
            "redis": redis_status,
            "red": "interna",
        }
    )


@app.get("/health")
def health():
    """Healthcheck: 200 si la API responde; informa el estado de Redis."""
    try:
        redis_client.ping()
        redis_status = "ok"
    except redis.RedisError:
        redis_status = "down"

    return jsonify({"status": "ok", "hostname": HOSTNAME, "redis": redis_status}), 200


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("APP_PORT", "5000")))
