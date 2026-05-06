@echo off
cd /d "%~dp0"
PowerShell -ExecutionPolicy Bypass -File "sign-rdp.ps1"
pause
