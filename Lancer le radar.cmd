@echo off
title Radar avions
rem Lance le relais local et ouvre le radar dans le navigateur. Fermer cette fenetre arrete le radar.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0radar.ps1" %*
pause
