#!/usr/bin/env bash
# Fast local dev loop for kverna.
#
# Runs the app NATIVELY with `uvicorn --reload` (sub-second restarts on code
# edits) while the support services (ChromaDB / SearXNG / ntfy) run in Docker.
# This sidesteps the Docker rebuild: the image COPYs a frozen snapshot of the
# source, so an edit only shows up after `docker compose up -d --build`. Running
# uvicorn against the working tree removes that step entirely.
#
# Two separate "see your change" loops — neither needs a rebuild:
#   * Python edits (app.py, routes/, src/, services/) -> uvicorn auto-restarts
#     in ~1s. Just refresh the browser.
#   * static/js/*, CSS, HTML templates -> nothing to rebuild; the app serves
#     them from disk on every request. Hard-refresh the browser (Ctrl-Shift-R).
#
# Not for production. First run needs the venv (see README / CLAUDE.md):
#   python3 -m venv venv && ./venv/bin/pip install -r requirements.txt
#
# Env overrides: DEV_HOST (default 127.0.0.1), DEV_PORT (default 7000),
#   VENV (default ./venv), DEV_NO_DOCKER=1 (skip the Docker support services).
set -euo pipefail
cd "$(dirname "$0")"

VENV="${VENV:-venv}"
HOST="${DEV_HOST:-127.0.0.1}"
PORT="${DEV_PORT:-7000}"

if [ ! -x "$VENV/bin/python" ]; then
  echo "!! No venv at '$VENV'. Create it first:" >&2
  echo "     python3 -m venv venv && ./venv/bin/pip install -r requirements.txt" >&2
  echo "   (Debian: 'sudo apt install python3.12-venv' if venv creation fails.)" >&2
  exit 1
fi

# Support services in Docker. Optional — without them the app degrades to its
# keyword fallback, so a Docker outage shouldn't block native dev.
if [ "${DEV_NO_DOCKER:-0}" != "1" ]; then
  if docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    # Free port $PORT: the bundled app container has restart:unless-stopped,
    # so it may be running and would collide with native uvicorn.
    echo ">> stopping dockerized odysseus (frees port $PORT, if running)"
    docker compose stop odysseus >/dev/null 2>&1 || true
    echo ">> starting support services (chromadb, searxng, ntfy)"
    docker compose up -d chromadb searxng ntfy
  else
    echo "!! Docker not reachable — starting WITHOUT support services." >&2
    echo "   Vector/search features fall back to keyword mode. If Docker" >&2
    echo "   Desktop is stopped: systemctl --user start docker-desktop" >&2
    echo "   (Or set DEV_NO_DOCKER=1 to silence this.)" >&2
  fi
fi

echo ">> uvicorn (reload) on http://$HOST:$PORT  —  Ctrl-C to stop"
exec "$VENV/bin/python" -m uvicorn app:app --host "$HOST" --port "$PORT" --reload
