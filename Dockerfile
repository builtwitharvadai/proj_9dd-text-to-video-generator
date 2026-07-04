# syntax=docker/dockerfile:1.6

# =============================================================================
# Stage 1: builder - install Python dependencies with build toolchain available
# =============================================================================
FROM python:3.11 AS builder

WORKDIR /app

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# Build tools required by native Python packages (psycopg2, tokenizers, etc.)
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        gcc \
        g++ \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt ./

RUN pip install --user --no-cache-dir -r requirements.txt

# =============================================================================
# Stage 2: runtime - minimal image, non-root user, healthcheck
# =============================================================================
FROM python:3.11-slim

# Runtime OS dependencies:
#   - curl: required by the HEALTHCHECK
#   - libpq5: runtime library for psycopg2-binary
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        curl \
        libpq5 \
    && rm -rf /var/lib/apt/lists/*

# Create dedicated non-root user (UID 1000) to run the application.
RUN groupadd --system --gid 1000 appuser \
    && useradd --system --uid 1000 --gid appuser --create-home --shell /bin/bash appuser

# Copy installed Python packages from the builder stage.
COPY --from=builder --chown=appuser:appuser /root/.local /home/appuser/.local

# Copy application source.
COPY --chown=appuser:appuser app/ /app/app/

WORKDIR /app

USER appuser

ENV PATH=/home/appuser/.local/bin:$PATH \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD curl -f http://localhost:8000/health || exit 1

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
