# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Odysseus — a self-hosted AI workspace (chat, agents, deep research, documents,
email, notes, calendar, local-model serving) built as a single FastAPI app.
This checkout (`kverna`) began as a fork of `pewdiepie-archdaemon/odysseus` but
is now a **standalone project** — its git history was rewritten to a fresh root
commit and it no longer tracks or syncs with the original.

## Git workflow (this repo specifically)

- **Standalone, single branch.** Work happens on `kverna` (the default branch).
  `origin` → `Hampternt/odysseus` is the only remote (the user's own repo). There
  is **no `upstream` remote** and no `dev`/`main` mirror branches.
- **Do NOT** re-add an `upstream` remote or attempt `git merge upstream/dev` —
  this project is intentionally disconnected from the original and does not pull
  its updates. (History was severed on 2026-06-28; a local `backup/pre-clean`
  branch still holds the old fork history as a safety net.)
- **Avoid needless file renames / broad rebranding** — keep diffs small and
  single-purpose. The stack is namespaced via `COMPOSE_PROJECT_NAME=kverna` in
  `.env` (containers run as `kverna-*`), not by renaming compose files.

## Running it

Docker (full stack: Odysseus + ChromaDB + SearXNG + ntfy):
```bash
docker compose up -d --build          # rebuild after code edits — source is COPYed in, not bind-mounted
docker compose logs --tail=120 odysseus
docker compose config                 # validate compose changes
```
App serves at `http://localhost:7000` (auth enabled; first admin password is
printed in the odysseus logs on a fresh `data/`).

Native (faster edit→reload loop, and required for the test suite):
```bash
python3 -m venv venv && source venv/bin/activate
pip install -r requirements.txt       # requirements-optional.txt unlocks PDF/Office/STT/DDG extras
python -m uvicorn app:app --host 127.0.0.1 --port 7000 --reload
```
`./dev.sh` wraps this: it runs the app natively under `uvicorn --reload` (sub-second
restarts; no Docker rebuild) while bringing up the support services in Docker.
Env overrides: `DEV_HOST`, `DEV_PORT`, `VENV`, `DEV_NO_DOCKER=1` (skip Docker).

Docker on this machine runs via **Docker Desktop** (context `desktop-linux`); the
user is not in the `docker` group, so the system socket needs sudo. If `docker`
errors with a missing socket, start Desktop: `systemctl --user start docker-desktop`.

## Testing

Pytest with `asyncio_mode = "auto"`. Use the project venv (`./venv/bin/python`)
so it doesn't fall back to system Python — or `docker compose exec odysseus`.

```bash
./venv/bin/python -m pytest                              # full suite
./venv/bin/python -m pytest tests/test_<file>.py         # single file
./venv/bin/python -m pytest tests/test_<file>.py::test_x # single test
```

Tests are auto-tagged at collection time (`tests/conftest.py` + `tests/_taxonomy.py`)
with `area_*` (security, routes, services, cli, js, unit, …) and finer `sub_*`
markers **derived from the filename** — there is no manual marker bookkeeping.
Run focused slices with the wrapper:
```bash
./venv/bin/python tests/run_focus.py --area security
./venv/bin/python tests/run_focus.py --area services --sub-area cookbook
./venv/bin/python tests/run_focus.py --fast            # excludes `slow`-marked tests
```
`tests/TESTING_STANDARD.md` is the authoritative test policy (determinism,
isolation, behavior-vs-source-text). `tests/run_order_report.py` surfaces
order-sensitive coupling. Other quick checks: `python -m py_compile <files>`,
`node --check static/js/<file>.js`, `git diff --check`.

## Architecture

**Composition root.** `app.py` (~1200 lines) is the wiring layer: it creates the
FastAPI app, calls `initialize_managers()` (`src/app_initializer.py`) to build the
singleton managers (session, memory, RAG, model discovery, presets, skills,
research, chat processor, webhooks, …), then mounts ~55 routers. Routers are
wired by `setup_<area>_routes(<managers>)` factory functions — **dependencies are
injected as arguments, not pulled from globals.** To trace a feature, find its
`setup_*_routes` call in `app.py`, then follow the manager(s) passed in.

**Layers.**
- `routes/` — thin HTTP/API endpoints (one module per feature area).
- `src/` and `services/` — business logic: agent loop (`src/agent_loop.py`,
  `src/agent_tools/`), LLM access (`src/llm_core.py`, `src/model_discovery.py`),
  chat (`src/chat_processor.py`), RAG/memory (`src/rag_manager.py`,
  `src/memory*.py`, `src/chroma_client.py`, `src/embeddings.py`), deep research,
  and `services/` subpackages (`hwfit` = Cookbook model-fit, `search`, `tts`,
  `stt`, `research`, `memory`, `shell`, `docs`).
- `core/` — cross-cutting infra: `auth.py`, `database.py`, `middleware.py`,
  `models.py` (SQLAlchemy), `session_manager.py`.
- `mcp_servers/` + `src/mcp_manager.py` + `src/builtin_mcp.py` — MCP tool
  servers the agent can call. `integrations/` and `companion/` are external
  client bridges.
- `static/` — frontend: `index.html` + `app.js` + ~87 ES modules in
  `static/js/`. **No build step** — plain modules served as-is.
- `scripts/odysseus-*` — CLI wrappers (mail, calendar, memory, notes, gallery,
  backup, …) sharing `scripts/_lib`.

**Data.** SQLAlchemy over SQLite (`data/app.db`) for sessions/messages/documents;
ChromaDB (separate service via `chromadb-client`) + `fastembed` for vectors
(RAG, semantic memory, tool selection). The app **degrades to keyword fallback**
if the vector store is unavailable. All runtime state lives under `data/`
(gitignored), keyed off `.app_key`.

## Hard conventions (enforced; see CONTRIBUTING.md)

- **No hardcoded paths/ports/URLs.** Every persisted file/dir has a named
  constant in `src/constants.py` (the single source of truth; `core/constants.py`
  only re-exports). `DATA_DIR` is the *only* place `ODYSSEUS_DATA_DIR` is read —
  import the specific constant (`AUTH_FILE`, `SETTINGS_FILE`, `CHROMA_DIR`, …)
  rather than re-deriving `os.path.join(DATA_DIR, …)`. For internal/loopback
  URLs use `internal_api_base()`. Add a new constant if one is missing. The
  source tree is **read-only in Docker** and `/app/...` doesn't exist on native
  runs, so guard directory creation to degrade gracefully.
- **Visual changes have a style gate.** Any change to buttons, icons, fonts,
  colors, spacing, layout, CSS/HTML/SVG, or a `static/js/` module that draws to
  the DOM must reuse existing CSS variables (`--red`, `--fg`, `--bg`, `--card`,
  `--border`) and existing component classes — no new color/size/spacing values,
  no parallel widgets. **No Unicode emoji in UI or code** — use inline
  monochrome SVG or plain text. Mono font is `Fira Code`; dark theme is default.
  Run the app and check it in a browser before claiming a visual change is done.
- **Commits:** Conventional Commits — `type(scope): summary`
  (`fix`, `feat`, `refactor`, `docs`, `test`, `chore`, `ci`).
- Keep changes small and single-purpose; don't mix refactors/file-moves with
  behavior changes.

More detail: `README.md`, `docs/setup.md` (deployment, GPU, config vars),
`CONTRIBUTING.md`, `tests/README.md`.
