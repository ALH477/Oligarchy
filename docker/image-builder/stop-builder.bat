@echo off
REM SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
REM SPDX-License-Identifier: BSD-3-Clause
REM Stops the Oligarchy image builder. The Nix store volume is kept, so the next start is fast.
cd /d "%~dp0"
docker compose down
echo Stopped. The Nix store volume (oligarchy-nix-store) was kept.
pause
