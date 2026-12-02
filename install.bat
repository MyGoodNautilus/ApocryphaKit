@echo off
setlocal
title ApocryphaKit - install
pushd "%~dp0"

echo ==========================================
echo   ApocryphaKit - IRON EDEN mod loader - By Sir Nautilus or My Good Nautilus or Mammoth or whoever he is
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

%PY% "ApocryphaKit\tools\apocrypha.py" install --game "%~dp0."
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (
    echo Install complete. Launch IRON EDEN as usual and open MODS.
) else (
    echo Install failed with code %RC%.
)
echo.
pause
popd
exit /b %RC%
