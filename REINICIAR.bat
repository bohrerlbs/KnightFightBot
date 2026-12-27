@echo off
rem Reinicia launcher e bots KF ligados, um a cada 45s (ver reiniciar.ps1)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0reiniciar.ps1"
