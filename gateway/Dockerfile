# Multi-stage, hardened, non-root Dockerfile for Lektor Gateway
FROM python:3.12-slim AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /build
COPY pyproject.toml ./
COPY src ./src

RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --upgrade pip \
    && /opt/venv/bin/pip install .

FROM python:3.12-slim AS runtime

ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN groupadd --system --gid 10001 lektor \
    && useradd --system --uid 10001 --gid lektor --no-create-home lektor

COPY --from=builder /opt/venv /opt/venv

USER lektor
WORKDIR /app
EXPOSE 8090

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8090/healthz', timeout=2)"]

CMD ["uvicorn", "lektor_gateway.main:create_app", "--factory", "--host", "0.0.0.0", "--port", "8090", "--no-access-log"]
