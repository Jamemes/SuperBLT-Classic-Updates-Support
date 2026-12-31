@echo off
cd /d "%~dp0"
if not exist config.auto.json (echo Run Initialize.cmd first.& pause & exit /b 1)
if not exist job.local.json (echo Run Initialize.cmd first.& pause & exit /b 1)
powershell.exe -NoProfile -File "%~dp0Runner.ps1" -JobPath "%~dp0job.local.json"
pause
