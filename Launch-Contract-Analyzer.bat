@echo off
setlocal
title Contract Analyzer
rem =============================================================
rem  Contract Analyzer - one double-click to launch the app:
rem    1. Starts Docker Desktop if needed, waits for the engine
rem    2. Starts backend  (redis + flask:5000 + celery + mcp:6000)
rem    3. Waits until Flask + MCP answer, then starts the frontend
rem    4. Opens http://localhost:3000 in your browser
rem  First run also seeds the frontend dependencies (npm install).
rem  To stop everything, run STOP_ALL.bat
rem =============================================================
set "ROOT=%~dp0"
set "CA=%ROOT%contract_Analyzer"
set "FE=%ROOT%frontend-updated"
set "PY=python"

where docker >nul 2>nul
if errorlevel 1 ( echo [ERROR] Docker not found. Install Docker Desktop first. & pause & exit /b 1 )
where node >nul 2>nul
if errorlevel 1 ( echo [ERROR] Node.js not found. Install Node 18+. & pause & exit /b 1 )

echo [1/4] Checking Docker engine ...
docker info >nul 2>nul
if errorlevel 1 (
  echo Docker engine is down - starting Docker Desktop ...
  start "" "%ProgramFiles%\Docker\Docker\Docker Desktop.exe"
  echo Waiting for the engine (up to 4 minutes) ...
  powershell -NoProfile -Command "$t=48; while ($t -gt 0) { docker info 2>$null >$null; if ($LASTEXITCODE -eq 0) { exit 0 }; Start-Sleep 5; $t-- }; exit 1"
  if errorlevel 1 ( echo [ERROR] Docker engine did not start. Open Docker Desktop manually, then re-run. & pause & exit /b 1 )
)
echo [OK] Docker engine is up.

echo.
echo [2/4] Starting backend (redis, flask, celery, mcp) ...
pushd "%CA%"
docker compose -f docker-compose.YML up -d
if errorlevel 1 ( echo [ERROR] docker compose failed. & popd & pause & exit /b 1 )
popd

echo.
echo [3/4] Waiting for backend services ...
powershell -NoProfile -Command "$t=36; while ($t -gt 0) { try { $r = Invoke-RestMethod 'http://localhost:5000/health' -TimeoutSec 5; if ($r.status -eq 'ok') { exit 0 } } catch {}; Start-Sleep 5; $t-- }; exit 1"
if errorlevel 1 ( echo [WARN] Flask did not answer in time - continuing anyway. ) else ( echo [OK] Flask is up. )
powershell -NoProfile -Command "$t=36; while ($t -gt 0) { try { $r = Invoke-RestMethod 'http://localhost:6000/multrag_health' -TimeoutSec 5; if ($r.multrag_available) { exit 0 } } catch {}; Start-Sleep 5; $t-- }; exit 1"
if errorlevel 1 ( echo [WARN] MCP Multi-RAG did not answer in time - continuing anyway. ) else ( echo [OK] MCP Multi-RAG is up. )

echo.
echo [4/4] Starting frontend (production server - low memory) ...
if not exist "%FE%\node_modules" (
  echo Installing frontend dependencies (one time) ...
  pushd "%FE%"
  call npm install
  popd
)
rem Production build uses far less RAM than the dev server.
rem Rebuild only when the last build is missing or sources changed.
if not exist "%FE%\.next\BUILD_ID" (
  echo Building frontend (one time per code change) ...
  pushd "%FE%"
  call npm run build
  popd
)
start "ContractAnalyzer-Frontend" cmd /k "cd /d %FE% && npm start"
powershell -NoProfile -Command "$t=24; while ($t -gt 0) { try { $r = Invoke-WebRequest -UseBasicParsing 'http://localhost:3000' -TimeoutSec 5; if ($r.StatusCode -eq 200) { exit 0 } } catch {}; Start-Sleep 5; $t-- }; exit 1"
if errorlevel 1 ( echo [WARN] Frontend did not answer in time - check the Frontend window. ) else ( echo [OK] Frontend is up. )
start "" "http://localhost:3000"

echo.
echo ================================================================
echo  APP IS RUNNING
echo    App      : http://localhost:3000
echo    Flask    : http://localhost:5000  (/upload, /status/^<id^>, /loan_stats)
echo    MCP      : http://localhost:6000  (Multi-RAG audit + stress + brief)
echo    Stop     : run STOP_ALL.bat (or close the Frontend window + docker stop)
echo ================================================================
pause
