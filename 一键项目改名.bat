@echo off
setlocal EnableExtensions EnableDelayedExpansion
rem ============================================================
rem  Java/Maven project rebrand tool launcher
rem  Put this bat + project-rebrand.ps1 in the project root,
rem  then double-click this bat to open the GUI.
rem  CLI args are forwarded, e.g.:  this.bat -Cli -WhatIf ...
rem ============================================================
set "PROJ=%~dp0"
if "%PROJ:~-1%"=="\" set "PROJ=%PROJ:~0,-1%"
for %%I in ("%PROJ%") do set "PARENT=%%~dpI"
if not exist "%PROJ%\project-rebrand.ps1" (
  echo [ERROR] project-rebrand.ps1 not found next to this bat.
  pause
  exit /b 1
)
rem Move cwd OUT of the project so the root folder can be renamed later.
cd /d "%PARENT%"
powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%PROJ%\project-rebrand.ps1" %*
set "RC=%ERRORLEVEL%"
if "%RC%"=="10" (
  rem Helper lives outside the project (TEMP, or the project parent folder when
  rem TEMP is not writable), so renaming the project cannot break it.
  set "HELPER="
  if exist "%TEMP%\rebrand_finish.bat" set "HELPER=%TEMP%\rebrand_finish.bat"
  if not defined HELPER if exist "%PARENT%\rebrand_finish.bat" set "HELPER=%PARENT%\rebrand_finish.bat"
  if defined HELPER (
    start "" cmd /c "!HELPER!"
  ) else (
    echo [WARN] Root folder rename helper not found. Please rename the project folder manually.
  )
)
if not "%RC%"=="0" if not "%RC%"=="10" echo [WARN] Tool exited with code %RC%.
pause
endlocal
