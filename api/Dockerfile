# ---------------------------------------------------------------------------
# Imagen de la API (Flask + Gunicorn) - usuario sin privilegios + HEALTHCHECK
# ---------------------------------------------------------------------------
FROM python:3.12-slim

# Salida sin buffer y sin archivos .pyc dentro del contenedor
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    APP_PORT=5000

WORKDIR /app

# Las dependencias se copian primero para aprovechar la caché de capas
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

# Usuario y grupo sin privilegios (UID/GID 10001, sin shell ni home)
RUN groupadd --gid 10001 appuser \
    && useradd --uid 10001 --gid appuser --no-create-home \
       --shell /usr/sbin/nologin appuser

COPY --chown=appuser:appuser app.py ./

# A partir de aquí el contenedor deja de ser root
USER 10001:10001

EXPOSE 5000

# HEALTHCHECK nativo contra /health (sin curl, solo stdlib de Python)
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
    CMD python -c "import sys, urllib.request; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:5000/health', timeout=2).status == 200 else 1)"

# 2 workers: suficiente para el límite de cpus: 0.5 de cada réplica
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", "--access-logfile", "-", "app:app"]
