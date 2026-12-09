@echo off
chcp 65001 >nul
setlocal
title rtx-sweetspot-kit (Windows) · Tensor Core 算力解锁助手 (nv-uefi-unlocker)

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0win_unlock_helper.ps1" %*
set "EC=%errorlevel%"
if not "%EC%"=="0" (
    echo.
    echo [提示] 助手退出，返回码: %EC%
    pause
)
exit /b %EC%
