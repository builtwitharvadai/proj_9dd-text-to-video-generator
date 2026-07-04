# Text-to-Video Generator

Convert long-form text into narrated, scene-aware video content by combining natural language understanding, prompt engineering, image generation, text-to-speech, and video assembly into a single asynchronous pipeline.

## Overview

The Text-to-Video Generator ingests raw text (articles, blog posts, scripts, short stories) and produces a fully rendered video with:

- Scene-by-scene visual planning derived from the source text
- AI-generated imagery for each scene
- Synthesized narration timed to scene boundaries
- Final video assembly with transitions, subtitles, and audio mixing

The system is designed as a modular, container-first FastAPI application with Celery-based background processing so that long-running generation jobs never block the API.

## Technology Stack

- **Language:** Python 3.11
- **Web framework:** FastAPI + Uvicorn (async, OpenAPI-native)
- **Task queue:** Celery 5 with Redis 7 as the broker and result backend
- **Database:** PostgreSQL 15 (persistent job state, cost tracking, analysis results)
- **ORM & migrations:** SQLAlchemy 2.0, Alembic
- **NLP:** spaCy 3.7, Hugging Face Transformers 4.35, PyTorch 2.1
- **Config & validation:** Pydantic 2, pydantic-settings, python-dotenv
- **Observability:** Prometheus client, structured logging, health checks
- **Quality:** pytest, pytest-asyncio, pytest-cov, black, flake8, mypy
- **Runtime:** Docker + Docker Compose (multi-stage build, non-root user, healthcheck)

## Prerequisites

Before running the project you need:

- [Docker Engine](https://docs.docker.com/engine/install/) 24.x or newer
- [Docker Compose](https://docs.docker.com/compose/install/) v2 (bundled with Docker Desktop)
- Git
- At least 4 GB of free RAM and 10 GB of free disk (models are large)

You do **not** need Python, PostgreSQL, or Redis installed on the host — everything runs in containers.

## Quick Start

```bash
# 1. Clone the repository
git clone <repository-url>
cd text-to-video-generator

# 2. Copy the environment template and edit values as needed
cp .env.example .env

# 3. Build images and start every service (API, worker, Redis, Postgres)
docker compose up --build

# 4. In another terminal, follow logs for a specific service
docker compose logs -f api
```

Once the stack is healthy the API is reachable at:

- **API root:** http://localhost:8000
- **Interactive docs (Swagger UI):** http://localhost:8000/docs
- **OpenAPI schema:** http://localhost:8000/openapi.json
- **Health check:** http://localhost:8000/health

To stop everything:

```bash
docker compose down            # keep volumes
docker compose down -v         # remove Postgres/Redis volumes as well
```

## Development Workflow

The `app/` directory is mounted into the container for hot reload, so most Python changes take effect on save without rebuilding.

Common development tasks:

```bash
# Rebuild after changing requirements.txt or the Dockerfile
docker compose build

# Open a shell inside the API container
docker compose exec api bash

# Run the full test suite with coverage
docker compose exec api pytest --cov=app --cov-report=term-missing

# Type-check the codebase
docker compose exec api mypy app

# Lint & format
docker compose exec api flake8 app
docker compose exec api black app

# Create a new Alembic migration
docker compose exec api alembic revision --autogenerate -m "describe change"

# Apply migrations
docker compose exec api alembic upgrade head

# Inspect Celery workers
docker compose exec celery-worker celery -A app.celery_app inspect active
```

### Branching & Commits

- Work on feature branches: `feature/<short-description>` or `fix/<short-description>`
- Keep commits small and focused; write meaningful commit messages
- Rebase on `main` before opening a pull request
- CI must be green (lint, type-check, tests) before review

## API Documentation

FastAPI exposes an auto-generated OpenAPI specification. When the stack is running you can explore endpoints interactively:

- Swagger UI: `http://localhost:8000/docs`
- ReDoc: `http://localhost:8000/redoc`
- Machine-readable schema: `http://localhost:8000/openapi.json`

All endpoints are versioned under `/api/v1/` (e.g. `POST /api/v1/analyze` to submit text for analysis).

## Project Structure

```
.
├── app/                         # FastAPI application (mounted for hot reload)
│   ├── api/                     # HTTP routers (versioned under v1/)
│   ├── core/                    # Config, logging, database session
│   ├── models/                  # SQLAlchemy ORM models
│   ├── schemas/                 # Pydantic request/response schemas
│   ├── services/                # Business logic (analysis, TTS, storage, ffmpeg, ...)
│   ├── tasks/                   # Celery task definitions
│   ├── middleware/              # Rate limiting, error handling
│   ├── celery_app.py            # Celery entry point
│   └── main.py                  # FastAPI entry point
├── frontend/                    # React/Vite frontend (job submission & tracking UI)
├── migrations/                  # Alembic migrations
├── tests/                       # Pytest suite
├── k8s/                         # Kubernetes manifests (staging/production)
├── terraform/                   # Infrastructure as code
├── .github/workflows/           # CI/CD pipelines
├── Dockerfile                   # Multi-stage build for the API + worker image
├── docker-compose.yml           # Local development stack
├── .dockerignore                # Build-context exclusions
├── .env.example                 # Environment variable template
├── requirements.txt             # Pinned Python dependencies
└── README.md                    # You are here
```

## Environment Variables

All configuration is supplied through environment variables (12-factor). Copy `.env.example` to `.env` and adjust the values for your environment. Never commit `.env` — it is ignored by `.gitignore`.

Key variables:

| Variable | Purpose | Example |
|----------|---------|---------|
| `ENVIRONMENT` | Deployment context | `development`, `staging`, `production` |
| `LOG_LEVEL` | Application log verbosity | `INFO`, `DEBUG`, `WARNING` |
| `API_HOST` | Bind address for Uvicorn | `0.0.0.0` |
| `API_PORT` | Port for the FastAPI service | `8000` |
| `POSTGRES_USER` | Postgres user | `t2v_user` |
| `POSTGRES_PASSWORD` | Postgres password | `changeme` |
| `POSTGRES_DB` | Database name | `t2v` |
| `POSTGRES_HOST` | Database host (service name in compose) | `db` |
| `POSTGRES_PORT` | Database port | `5432` |
| `REDIS_URL` | Redis connection string | `redis://redis:6379/0` |
| `CELERY_BROKER_URL` | Celery broker URL | `redis://redis:6379/0` |
| `CELERY_RESULT_BACKEND` | Celery result backend URL | `redis://redis:6379/1` |

Secrets (API keys, third-party tokens) belong in `.env` locally and in your secrets manager (Kubernetes Secrets, AWS Secrets Manager, etc.) in shared environments.

## Troubleshooting

**`docker compose up` hangs on model download.**
The first build pulls large ML models (spaCy, transformers). This can take several minutes on a slow connection. Subsequent builds use Docker's layer cache.

**`api` container exits immediately with a database error.**
Postgres may still be initializing on first run. The Compose stack declares `depends_on` but does not wait for readiness; simply run `docker compose up` again, or add a retry inside your entrypoint. Check `docker compose logs db` for the actual error.

**Port already in use.**
Something else on your machine is bound to `8000`, `5432`, or `6379`. Either stop the offending process or override the host port in `docker-compose.override.yml` (this file is git-ignored).

**Changes to Python code aren't picked up.**
Uvicorn is started with `--reload` in development. Confirm the `./app` volume mount is present in `docker-compose.yml` and that your editor is saving into the same directory.

**`Permission denied` writing to a mounted volume on Linux.**
The container runs as UID 1000 (`appuser`). Ensure the host directory is writable by that UID, or adjust ownership: `sudo chown -R 1000:1000 ./app`.

**Celery worker doesn't pick up tasks.**
Verify Redis is healthy (`docker compose exec redis redis-cli ping` should return `PONG`) and that `CELERY_BROKER_URL` in `.env` points to `redis://redis:6379/0`.

**Out of disk space during builds.**
Prune unused images and volumes: `docker system prune -a --volumes`.

## Contributing

Contributions are welcome. To keep the codebase healthy:

1. **Fork & branch.** Create a feature branch off `main`.
2. **Follow the style guide.** Format with `black`, lint with `flake8`, and type-check with `mypy`. Configure your editor to run these on save.
3. **Write tests.** New logic requires unit tests; changed behavior requires regression tests. Aim for at least 80% coverage on touched files.
4. **Keep PRs focused.** One logical change per PR. Include a clear description and screenshots or curl examples for API changes.
5. **Update documentation.** If you change public behavior, update the README, API docstrings, and `.env.example` as needed.
6. **CI must be green.** All checks (tests, lint, type-check, docker build) must pass before review.
7. **Be respectful.** Follow the project code of conduct in all interactions.

## License

See the `LICENSE` file for details.
