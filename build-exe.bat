@echo off
setlocal
set "HERE=%~dp0"
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" (
  echo [ERROR] .NET Framework csc.exe not found.
  pause
  exit /b 1
)
"%CSC%" /nologo /target:winexe /platform:anycpu /optimize+ /reference:System.Windows.Forms.dll /resource:"%HERE%project-rebrand.ps1",RebrandScript.ps1 /out:"%HERE%项目改名工具.exe" "%HERE%Launcher.cs"
if errorlevel 1 (
  echo [ERROR] Build failed.
  pause
  exit /b 1
)
echo [OK] Built: %HERE%项目改名工具.exe
pause