@echo off
setlocal
title VRAM Stressor - Environment Setup

:: Switch to the folder where this .bat script is located
cd /d "%~dp0"

:: Check that Python is available in PATH
where python >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Python was not found in PATH.
    echo Install Python 3.10+ and make sure "Add Python to PATH" is checked.
    echo.
    pause
    exit /b 1
)

:: Create the virtual environment if it does not already exist
if exist "venv\Scripts\python.exe" (
    echo Virtual environment already exists in "%~dp0venv".
) else (
    echo Creating virtual environment in "%~dp0venv"...
    python -m venv venv
    if errorlevel 1 (
        echo [ERROR] Failed to create virtual environment.
        echo.
        pause
        exit /b 1
    )
)

echo.
echo Activating virtual environment and installing PyTorch (CUDA 12.6)...
call "%~dp0venv\Scripts\activate.bat"

python -m pip install --upgrade pip
pip install torch --index-url https://download.pytorch.org/whl/cu126
if errorlevel 1 (
    echo.
    echo [ERROR] PyTorch installation failed.
    echo.
    pause
    exit /b 1
)

echo.
echo Setup complete!
pause