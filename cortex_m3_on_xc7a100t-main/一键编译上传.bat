@echo off
chcp 65001 >nul
cd /d "%~dp0"
set "PYTHONUTF8=1"
if exist "%~dp0.tools\arm-gnu\bin\arm-none-eabi-gcc.exe" set "ARM_GCC_BIN=%~dp0.tools\arm-gnu\bin"

where py >nul 2>nul
if not errorlevel 1 (
    py -3 "%~dp0build_and_upload.py" %*
    exit /b %errorlevel%
)
where python >nul 2>nul
if not errorlevel 1 (
    python "%~dp0build_and_upload.py" %*
    exit /b %errorlevel%
)
if exist "%LOCALAPPDATA%\Programs\Python\Python38\python.exe" (
    "%LOCALAPPDATA%\Programs\Python\Python38\python.exe" "%~dp0build_and_upload.py" %*
    exit /b %errorlevel%
)
echo Python not found. Please install Python 3.8+.
pause
exit /b 1
