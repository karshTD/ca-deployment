@echo off
setlocal
title Contract Analyzer - One-Click Full Stack
rem =====================================================================
rem  START_ALL.bat — one double-click brings up EVERYTHING:
rem   1. Docker backend  (redis + flask:5000 + celery + mcp:6000)
rem   2. Complaints FAISS index (only if missing)
rem   3. 4-domain Multi-RAG corpus  (seed 34 shards -> build indexes)
rem   4. Benchmark (retrieval quality + determinism + stress model)
rem   5. 8 parallel worker windows + 1 live monitor window
rem   6. Next.js frontend (dev server) + browser
rem  Run this file from the PBL folder. Requires: Docker Desktop,
rem  Python 3.10 (with pip), Node.js. Groq key optional (warns only).
rem =====================================================================
set "ROOT=%~dp0"
set "CA=%ROOT%contract_Analyzer"
set "FE=%ROOT%frontend-updated"
set "COMPOSE=docker-compose.YML"
set "PY=python"

echo ================================================================
echo  Contract Analyzer - Full Stack Launcher
echo  Root: %ROOT%
echo ================================================================

where docker >nul 2>nul
if errorlevel 1 ( echo [ERROR] Docker not found. Install Docker Desktop first. & pause & exit /b 1 )
where %PY% >nul 2>nul
if errorlevel 1 ( set "PY=py -3" & where py >nul 2>nul || ( echo [ERROR] Python not found. & pause & exit /b 1 ) )
where node >nul 2>nul
if errorlevel 1 ( echo [ERROR] Node.js not found. Install Node 18+. & pause & exit /b 1 )
echo [OK] docker + %PY% + node present.

rem ---- 0. Docker Desktop engine --------------------------------------
echo.
echo [0/6] Checking Docker engine ...
docker info >nul 2>nul
if not errorlevel 1 ( echo [OK] Docker engine is running. ) else (
  echo Docker engine is down - starting Docker Desktop ...
  if exist "%ProgramFiles%\Docker\Docker\Docker Desktop.exe" (
    start "" "%ProgramFiles%\Docker\Docker\Docker Desktop.exe"
  ) else (
    echo [ERROR] Docker Desktop.exe not found. Start Docker Desktop manually, then re-run. & pause & exit /b 1
  )
  echo Waiting for the engine ^(up to 4 minutes, first launch is slow^) ...
  call :wait_docker
  if errorlevel 1 ( echo [ERROR] Docker engine did not start in time. & pause & exit /b 1 )
  echo [OK] Docker engine is running.
)

findstr /B "GROQ_API_KEY=" "%CA%\.env" >nul 2>nul
if errorlevel 1 ( echo [WARN] No GROQ_API_KEY in contract_Analyzer\.env - Groq risk reports will fail, RAG still works. )

rem ---- 1. Docker backend -------------------------------------------
echo.
echo [1/6] Starting Docker backend ^(redis, flask, celery, mcp^) ...
pushd "%CA%"
docker compose -f %COMPOSE% up --build -d
if errorlevel 1 ( echo [ERROR] docker compose failed. & popd & pause & exit /b 1 )
popd

call :wait_url "http://localhost:5000/loan_stats" "Flask API" 60
call :wait_url "http://localhost:6000/loan_stats" "MCP server" 60

rem ---- 2. Complaints FAISS index (skip if present) ------------------
echo.
echo [2/6] Checking complaints FAISS index ...
if exist "%CA%\faiss_data\faiss_index.bin" (
  echo [OK] faiss_data\faiss_index.bin exists - skipping ingest.
) else (
  echo Ingest missing - embedding complaints inside celery container ^(5-10 min^) ...
  pushd "%CA%"
  docker compose -f %COMPOSE% exec -T celery_worker python ingest.py
  popd
)

rem ---- 3. Multi-RAG corpus ------------------------------------------
echo.
echo [3/6] Checking local Python RAG dependencies ...
%PY% -c "import faiss, sentence_transformers, sklearn, pydantic, requests" >nul 2>nul
if errorlevel 1 (
  echo Installing requirements-multrag.txt ...
  %PY% -m pip install -q -r "%CA%\requirements-multrag.txt"
  if errorlevel 1 ( echo [ERROR] pip install failed. & pause & exit /b 1 )
) else ( echo [OK] RAG dependencies present. )

echo.
echo [3b/6] Seeding 34-shard queue across 4 domains ...
pushd "%CA%"
%PY% pipeline/coordinator.py --seed
if errorlevel 1 ( echo [ERROR] seeding failed. & popd & pause & exit /b 1 )

echo.
echo [3c/6] Building 4 isolated RAG indexes ^(FAISS IndexFlatIP + FTS5^) ...
%PY% pipeline/build_indexes.py
if errorlevel 1 ( echo [ERROR] index build failed. & popd & pause & exit /b 1 )
popd

rem ---- 4. Benchmark --------------------------------------------------
echo.
echo [4/6] Running retrieval + determinism + stress benchmark ...
pushd "%CA%"
%PY% tests/benchmark_multi_rag.py
if errorlevel 1 ( echo [WARN] benchmark reported failures - see above. & popd & pause & exit /b 1 )
popd

rem ---- 5. Parallel workers + monitor ---------------------------------
echo.
echo [5/6] Launching 8 worker windows + live monitor ...
powershell -NoProfile -ExecutionPolicy Bypass -File "%CA%\pipeline\launch_workers.ps1" -Workers 8

rem ---- 6. Frontend ----------------------------------------------------
echo.
echo [6/6] Starting Next.js frontend ...
if not exist "%FE%\node_modules" (
  echo Installing frontend dependencies ^(one time^) ...
  pushd "%FE%"
  call npm install
  popd
)
start "ContractAnalyzer-Frontend" cmd /k "cd /d %FE% && npm run dev"
call :wait_url "http://localhost:3000" "Frontend" 24
start "" "http://localhost:3000"

echo.
echo ================================================================
echo  ALL SYSTEMS UP
echo   Frontend : http://localhost:3000
echo   Flask    : http://localhost:5000  ^(/upload, /status/^<id^>, /loan_stats^)
echo   MCP      : http://localhost:6000  ^(/audit_contract_multi_rag, /query_legal_domain,
echo                                        /run_financial_stress, /redressal_brief^)
echo   Queue    : %CA%\pipeline\queue.db  ^(8 workers + monitor in separate windows^)
echo   Stop everything with STOP_ALL.bat
echo ================================================================
pause
exit /b 0

:wait_docker
set /a DWAIT=0
:dockerwait
docker info >nul 2>nul
if not errorlevel 1 goto dockerok
set /a DWAIT+=1
if %DWAIT% GEQ 48 exit /b 1
ping -n 6 127.0.0.1 >nul
goto dockerwait
:dockerok
exit /b 0

:wait_url
set "WURL=%~1"
set "WNAME=%~2"
set "WTRIES=%~3"
echo Waiting for %WNAME% ^(%WURL%^) ...
powershell -NoProfile -Command "$t=%WTRIES%; while ($t -gt 0) { try { $r = Invoke-WebRequest -UseBasicParsing '%WURL%' -TimeoutSec 5; if ($r.StatusCode -eq 200) { exit 0 } } catch {}; Start-Sleep -Seconds 5; $t--; }; exit 1"
if errorlevel 1 ( echo [WARN] %WNAME% did not answer in time - continuing anyway. ) else ( echo [OK] %WNAME% is up. )
goto :eof
