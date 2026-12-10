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

:: Allow manual CUDA wheel override via first argument (e.g.: setup_env.bat cu134)
set "CUDA_TAG=%~1"
if not "%CUDA_TAG%"=="" (
    echo Using manual CUDA wheel override: %CUDA_TAG%
    goto :setup_venv
)

:: Auto-detect GPU 0 compute capability via nvidia-smi (matches cuda:0 in VRAM_Stressor.py)
where nvidia-smi >nul 2>&1
if errorlevel 1 (
    echo [WARN] nvidia-smi not found in PATH. Defaulting to cu132.
    set "CUDA_TAG=cu132"
    goto :setup_venv
)

for /f "usebackq tokens=1,2 delims=. " %%a in (`nvidia-smi -i 0 --query-gpu^=compute_cap --format^=csv^,noheader 2^>nul`) do (
    set "CC_MAJOR=%%a"
    set "CC_MINOR=%%b"
)

:: Validate that detected values are numeric (guards against nvidia-smi stdout errors)
if defined CC_MAJOR (
    echo %CC_MAJOR%| findstr /r "^[0-9][0-9]*$" >nul || set "CC_MAJOR="
)
if defined CC_MINOR (
    echo %CC_MINOR%| findstr /r "^[0-9][0-9]*$" >nul || set "CC_MINOR="
)

if not defined CC_MAJOR (
    echo [WARN] Could not detect GPU compute capability. Defaulting to cu132.
    set "CUDA_TAG=cu132"
    goto :setup_venv
)
if not defined CC_MINOR set "CC_MINOR=0"

:: Legacy GPUs (CC < 7.5: Maxwell/Pascal/Volta, e.g. GTX 10xx) -> cu126
:: Modern GPUs (CC >= 7.5: Turing through Blackwell+, RTX 20xx-50xx+) -> cu132
set "CUDA_TAG=cu132"
if %CC_MAJOR% LSS 7 set "CUDA_TAG=cu126"
if %CC_MAJOR% EQU 7 if %CC_MINOR% LSS 5 set "CUDA_TAG=cu126"

echo Detected GPU 0 Compute Capability: %CC_MAJOR%.%CC_MINOR% --^> selecting PyTorch %CUDA_TAG%

:setup_venv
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
echo Activating virtual environment and installing PyTorch (%CUDA_TAG%)...
call "%~dp0venv\Scripts\activate.bat"

python -m pip install --upgrade pip
pip install torch --index-url https://download.pytorch.org/whl/%CUDA_TAG%
if errorlevel 1 (
    echo.
    echo [ERROR] PyTorch installation failed.
    echo You can retry with a specific CUDA tag, e.g.: setup_env.bat cu134
    echo.
    pause
    exit /b 1
)

echo.
echo Setup complete!
pause