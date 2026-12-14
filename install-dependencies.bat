@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"

echo ==================================================
echo   CHRONOS SYSTEM - Windows Dependency Installer
echo ==================================================
echo.

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install-dependencies.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"

echo.
if "%EXIT_CODE%"=="0" (
    echo [OK] Setup check completed. You can now run AdmissionArchive.exe.
) else (
    echo [ERROR] Setup failed with exit code %EXIT_CODE%. See messages above.
)

if /I not "%~1"=="-NoPause" if /I not "%~1"=="-CheckOnly" (
    echo.
    pause
)
exit /b %EXIT_CODE%
