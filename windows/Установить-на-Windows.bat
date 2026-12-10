@echo off
chcp 65001 >nul
setlocal

set "LOCAL_PS1=%~dp0..\install.ps1"

if exist "%LOCAL_PS1%" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \"%LOCAL_PS1%\"'"
) else (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -Command \"[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; irm https://raw.githubusercontent.com/ritok1337/gemini-antigravity-proxy-macos/main/install.ps1 | iex\"'"
)
