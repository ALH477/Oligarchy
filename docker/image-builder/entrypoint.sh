#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Container entrypoint for the Oligarchy Docker image builder.
#   serve                 preflight, then the web wizard on :8787 (default)
#   build [image.json]    preflight, then build /config/image.json (or the given file)
#   validate [image.json] check an image.json without building
#   preview [image.json]  show the generated local.nix and the Nix command
#   outputs               list finished images in /out
#   preflight [--json]    run the preflight checks
#   anything else         executed as-is (e.g. bash)
set -euo pipefail

here=/opt/oligarchy-builder
mkdir -p "${OLIGARCHY_OUT:-/out}" "${OLIGARCHY_CONFIG:-/config}" "${OLIGARCHY_WORK:-/var/lib/oligarchy-builder}" 2>/dev/null || true

cmd=${1:-serve}
[ $# -gt 0 ] && shift || true

case "$cmd" in
  serve)
    bash "$here/preflight.sh" || echo "preflight reported an error; the wizard still starts so you can see why" >&2
    exec python3 "$here/server.py"
    ;;
  build|validate|preview)
    [ "$cmd" = build ] && { bash "$here/preflight.sh" || true; }
    exec python3 "$here/builder.py" "$cmd" "$@"
    ;;
  outputs)
    exec python3 "$here/builder.py" outputs
    ;;
  preflight)
    exec bash "$here/preflight.sh" "$@"
    ;;
  *)
    exec "$cmd" "$@"
    ;;
esac
