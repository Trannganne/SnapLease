@echo off
title SnapLease Web
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0chay-web.ps1" -Link
echo.
pause
