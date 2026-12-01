@echo off
title Not the Last Caretaker
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0CoopBridge.ps1"
pause
