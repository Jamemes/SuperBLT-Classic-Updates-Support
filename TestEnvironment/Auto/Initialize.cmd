@echo off
cd /d "%~dp0"
if not exist config.auto.json copy config.auto.example.json config.auto.json
if not exist job.local.json copy job.example.json job.local.json
notepad config.auto.json
