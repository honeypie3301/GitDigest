@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0"
title Build GitDigest EXE

call :load_msvc
if errorlevel 1 (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0desktop\install-build-tools.ps1"
    if errorlevel 1 goto :failed
    call :load_msvc
    if errorlevel 1 (
        echo Setup completed, but the x64 MSVC linker or Windows SDK could not be loaded.
        goto :failed
    )
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0desktop\build-windows.ps1"
if errorlevel 1 goto :failed
set "OUTPUT=%CD%\build\desktop-rust"
if defined GITDIGEST_BUILD_SUBDIR set "OUTPUT=%OUTPUT%\%GITDIGEST_BUILD_SUBDIR%"
if not exist "%OUTPUT%\GitDigest.exe" goto :missing_output
if not exist "%OUTPUT%\GitDigest-Windows-x64-Setup.exe" goto :missing_output

echo.
echo Build complete:
echo %OUTPUT%\GitDigest.exe
echo %OUTPUT%\GitDigest-Windows-x64-Setup.exe
if /i not "%~1"=="--no-open" (
    start "" explorer.exe "%OUTPUT%"
    pause
)
exit /b 0

:missing_output
echo The build did not produce both expected executables.
:failed
echo.
echo Build failed. Check the error above.
if /i not "%~1"=="--no-open" pause
exit /b 1

:load_msvc
call :check_msvc
if not errorlevel 1 exit /b 0
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" exit /b 1
set "VS_ROOT="
for /f "usebackq delims=" %%I in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS_ROOT=%%I"
if not defined VS_ROOT exit /b 1
if not exist "%VS_ROOT%\Common7\Tools\VsDevCmd.bat" exit /b 1
call "%VS_ROOT%\Common7\Tools\VsDevCmd.bat" -no_logo -arch=x64 -host_arch=x64
if errorlevel 1 exit /b 1
call :check_msvc
exit /b %errorlevel%

:check_msvc
if /i not "%VSCMD_ARG_TGT_ARCH%"=="x64" exit /b 1
for %%I in (link.exe) do if "%%~$PATH:I"=="" exit /b 1
for %%I in (kernel32.lib ucrt.lib vcruntime.lib) do if "%%~$LIB:I"=="" exit /b 1
exit /b 0
