@echo off
setlocal
title ApocryphaKit - uninstall
pushd "%~dp0"

echo ==========================================
echo   ApocryphaKit - uninstall
echo ==========================================
echo.

if not exist "ApocryphaKit\tools\apocrypha.py" (
    echo ApocryphaKit folder is missing next to this file.
    echo Keep install.bat, uninstall.bat and ApocryphaKit together in the game folder.
    echo.
    pause
    popd
    exit /b 1
)

set "PY="
py -3 --version >nul 2>nul
if not errorlevel 1 set "PY=py -3"
if not defined PY (
    python --version >nul 2>nul
    if not errorlevel 1 set "PY=python"
)
if not defined PY (
    echo Python 3 was not found on PATH.
    echo Install it from https://www.python.org/downloads/ and run this file again.
    echo.
    pause
    popd
    exit /b 1
)

%PY% "ApocryphaKit\tools\apocrypha.py" uninstall --game "%~dp0."
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (
    echo Uninstall complete. The original executable is back in place.
) else (
    echo Uninstall failed with code %RC%.
)
echo.
pause
popd
exit /b %RC%
