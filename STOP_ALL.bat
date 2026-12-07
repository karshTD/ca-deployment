@echo off
setlocal
title Contract Analyzer - Stop All
set "CA=%~dp0contract_Analyzer"
echo Stopping Docker backend ...
pushd "%CA%"
docker compose -f docker-compose.YML down
popd
echo.
echo Docker stack stopped.
echo Close the Frontend / worker / monitor windows manually if still open.
pause
