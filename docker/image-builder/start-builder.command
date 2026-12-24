#!/bin/bash
# SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Starts the Oligarchy image builder and opens the wizard in your browser.
# Double-click in Finder, or run ./start-builder.command in Terminal.
set -u
cd "$(dirname "$0")" || exit 1
URL=http://127.0.0.1:8787

fail() { echo "$1"; echo "Press Return to close."; read -r _; exit 1; }

if ! command -v docker >/dev/null 2>&1; then
  # Docker Desktop installs its CLI here; Finder does not always have it on PATH.
  [ -x /usr/local/bin/docker ] && PATH="/usr/local/bin:$PATH"
  [ -x "$HOME/.docker/bin/docker" ] && PATH="$HOME/.docker/bin:$PATH"
fi
command -v docker >/dev/null 2>&1 || fail "Docker was not found. Install Docker Desktop from https://www.docker.com/products/docker-desktop/ and start it."
docker info >/dev/null 2>&1 || fail "Docker is installed but not running. Start Docker Desktop, wait until it says it is running, then run this again."

if [ "$(uname -m)" = "arm64" ]; then
  echo "Apple Silicon Mac: the builder runs x86_64 images. If builds fail or are very slow,"
  echo "enable Docker Desktop > Settings > General > Use Rosetta for x86_64/amd64 emulation."
fi

echo "Building and starting the Oligarchy image builder. The first start downloads Nix and can take a few minutes..."
docker compose up --build -d || fail "docker compose failed. See the messages above."

echo "Waiting for the wizard at $URL ..."
for _ in $(seq 1 90); do
  if curl -fsS "$URL/api/health" >/dev/null 2>&1; then
    echo "Opening $URL"
    open "$URL"
    exit 0
  fi
  sleep 2
done
fail "The wizard did not answer within 3 minutes. Check it with: docker compose logs"
