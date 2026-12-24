@echo off
REM SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
REM SPDX-License-Identifier: BSD-3-Clause
REM Starts the Oligarchy image builder and opens the wizard in your browser.
setlocal
cd /d "%~dp0"
set "URL=http://127.0.0.1:8787"

where docker >nul 2>nul
if errorlevel 1 (
  echo Docker was not found. Install Docker Desktop from https://www.docker.com/products/docker-desktop/ and start it.
  pause
  exit /b 1
)

docker info >nul 2>nul
if errorlevel 1 (
  echo Docker is installed but not running. Start Docker Desktop, wait until it says it is running, then run this again.
  pause
  exit /b 1
)

echo Building and starting the Oligarchy image builder. The first start downloads Nix and can take a few minutes...
docker compose up --build -d
if errorlevel 1 (
  echo docker compose failed. See the messages above.
  pause
  exit /b 1
)

echo Waiting for the wizard at %URL% ...
set /a tries=0
:wait
curl -fsS "%URL%/api/health" >nul 2>nul && goto ready
set /a tries+=1
if %tries% geq 90 (
  echo The wizard did not answer within 3 minutes. Check it with: docker compose logs
  pause
  exit /b 1
)
timeout /t 2 /nobreak >nul
goto wait

:ready
echo Opening %URL%
start "" "%URL%"
endlocal
