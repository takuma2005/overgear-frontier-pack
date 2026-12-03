@echo off
chcp 65001 >nul
echo ====================================================
echo  OVERGEAR FRONTIER - GitHub 配信パック公開ツール
echo ====================================================
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0publish-to-github.ps1"
echo.
pause
