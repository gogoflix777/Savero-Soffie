@echo off
setlocal
cd /d "%~dp0desktop"
if exist "%~dp0desktop\target\release\savero-soffie.exe" (
    start "" "%~dp0desktop\target\release\savero-soffie.exe"
) else if exist "%~dp0desktop\target\debug\savero-soffie.exe" (
    start "" "%~dp0desktop\target\debug\savero-soffie.exe"
) else (
    cargo run --bin savero-soffie
)
