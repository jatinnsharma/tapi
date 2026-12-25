@echo off
title Tabi on laptop
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tool\laptop_preview.ps1" %*
pause
