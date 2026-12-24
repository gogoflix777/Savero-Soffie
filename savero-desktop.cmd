@echo off
setlocal
if /i "%~1"=="--dev" goto :dev_launch

if exist "%LOCALAPPDATA%\SaveroSoffie\savero-soffie.exe" (
    start "" "%LOCALAPPDATA%\SaveroSoffie\savero-soffie.exe"
    exit /b 0
)

:dev_launch
cd /d "%~dp0desktop"
if exist "%~dp0desktop\target\release\savero-soffie.exe" (
    start "" "%~dp0desktop\target\release\savero-soffie.exe"
) else if exist "%~dp0desktop\target\debug\savero-soffie.exe" (
    start "" "%~dp0desktop\target\debug\savero-soffie.exe"
) else (
    cargo run --bin savero-soffie
)
