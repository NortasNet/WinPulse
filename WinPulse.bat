@echo off
chcp 65001 >nul
title WinPulse — Windows PC Optimizer

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting Administrator privileges...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0WinPulse.ps1"
if %errorlevel% neq 0 (
    echo.
    echo WinPulse exited with code %errorlevel%.
    pause
)
