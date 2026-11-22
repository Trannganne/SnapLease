@echo off
set TS=tailscale
where tailscale >nul 2>nul || set TS="C:\Program Files\Tailscale\tailscale.exe"
%TS% funnel reset
if errorlevel 1 (echo Khong tat duoc link. Kiem tra Tailscale da cai va dang Connected.) else (echo Da tat link.)
echo.
pause
