#!/bin/bash
# SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Stops the Oligarchy image builder. The Nix store volume is kept, so the next start is fast.
cd "$(dirname "$0")" || exit 1
docker compose down
echo "Stopped. The Nix store volume (oligarchy-nix-store) was kept."
