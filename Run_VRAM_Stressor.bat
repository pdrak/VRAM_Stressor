@echo off
setlocal
title VRAM Stressor

:: Switch to the folder where this .bat script is located
cd /d "%~dp0"

:: Check that the virtual environment exists
if not exist "venv\Scripts\python.exe" (
    echo [ERROR] Virtual environment not found in "%~dp0venv".
    echo Please run setup_env.bat first.
    echo.
    pause
    exit /b 1
)

:: Check that the Python script exists
if not exist "VRAM_Stressor.py" (
    echo [ERROR] VRAM_Stressor.py was not found in "%~dp0".
    echo.
    pause
    exit /b 1
)

:: Run with default arguments (no args)
"%~dp0venv\Scripts\python.exe" "%~dp0VRAM_Stressor.py"

echo.
pause