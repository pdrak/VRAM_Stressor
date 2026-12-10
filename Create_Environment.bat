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

:: Query GPU 0 compute capability and driver version in one nvidia-smi call
where nvidia-smi >nul 2>&1
if not errorlevel 1 (
    for /f "usebackq tokens=1,2 delims=," %%a in (`nvidia-smi -i 0 --query-gpu^=compute_cap^,driver_version --format^=csv^,noheader 2^>nul`) do (
        set "CC_RAW=%%a"
        set "DRV_RAW=%%b"
    )
)

if defined CC_RAW (
    for /f "tokens=1,2 delims=. " %%a in ("%CC_RAW%") do (
        set "CC_MAJOR=%%a"
        set "CC_MINOR=%%b"
    )
)
if defined DRV_RAW (
    for /f "tokens=* delims= " %%a in ("%DRV_RAW%") do set "DRV_FULL=%%a"
)
if defined DRV_FULL (
    for /f "tokens=1 delims=." %%a in ("%DRV_FULL%") do set "DRV_MAJOR=%%a"
)

:: Validate that detected values are numeric
if defined CC_MAJOR (
    echo %CC_MAJOR%| findstr /r "^[0-9][0-9]*$" >nul || set "CC_MAJOR="
)
if defined CC_MINOR (
    echo %CC_MINOR%| findstr /r "^[0-9][0-9]*$" >nul || set "CC_MINOR="
)
if defined DRV_MAJOR (
    echo %DRV_MAJOR%| findstr /r "^[0-9][0-9]*$" >nul || set "DRV_MAJOR="
)

:: Allow manual CUDA wheel override via first argument (e.g.: setup_env.bat cu134)
set "CUDA_TAG=%~1"
if not "%CUDA_TAG%"=="" (
    echo Using manual CUDA wheel override: %CUDA_TAG%
    goto :check_driver
)

if not defined CC_MAJOR (
    echo [WARN] Could not detect GPU compute capability. Defaulting to cu132.
    set "CUDA_TAG=cu132"
    goto :check_driver
)
if not defined CC_MINOR set "CC_MINOR=0"

:: GTX 10xx through RTX 40xx (CC < 10.0) -> cu126 (widest driver compatibility)
:: RTX 50xx+ / Blackwell and newer (CC >= 10.0) -> cu132
set "CUDA_TAG=cu132"
if %CC_MAJOR% LSS 10 set "CUDA_TAG=cu126"

echo Detected GPU 0: CC %CC_MAJOR%.%CC_MINOR% ^| Driver %DRV_FULL% --^> selecting PyTorch %CUDA_TAG%

:check_driver
if not defined DRV_MAJOR goto :setup_venv

:: Check minimum driver version for the selected wheel
if /i "%CUDA_TAG:~0,4%"=="cu13" (
    if %DRV_MAJOR% LSS 580 (
        echo.
        echo [WARNING] NVIDIA Driver %DRV_FULL% is too old for %CUDA_TAG%!
        echo           CUDA 13.x requires driver 580+ ^(595+ recommended for native cu132^).
        echo           Update your NVIDIA driver or press Ctrl+C to cancel.
        echo.
        pause
    ) else if %DRV_MAJOR% LSS 595 (
        echo [INFO] Driver %DRV_FULL% works with %CUDA_TAG% via minor-version compatibility ^(595+ recommended^).
    )
) else if /i "%CUDA_TAG:~0,4%"=="cu12" (
    if %DRV_MAJOR% LSS 525 (
        echo.
        echo [WARNING] NVIDIA Driver %DRV_FULL% is too old for %CUDA_TAG%!
        echo           CUDA 12.x requires driver 525+.
        echo           Update your NVIDIA driver or press Ctrl+C to cancel.
        echo.
        pause
    )
)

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