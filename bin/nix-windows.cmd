@echo off
rem Run nix-windows from cmd.exe or anywhere PATH reaches (needs no execution-policy change).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0nix-windows.ps1" %*
exit /b %ERRORLEVEL%
