@echo off
setlocal

set "VCVARS=C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VCVARS%" (
  echo [ERROR] Could not find vcvars64.bat at "%VCVARS%"
  exit /b 1
)

call "%VCVARS%" >nul 2>&1

set "SCRIPT_DIR=%~dp0"
set "OUT_DIR=%SCRIPT_DIR%..\..\reframework\plugins"
if not exist "%OUT_DIR%" mkdir "%OUT_DIR%"

set "TARGET_DLL=%OUT_DIR%\sf6_toolkit_audio.dll"
set "OLD_DLL=%OUT_DIR%\sf6_toolkit_audio.dll.old"

if exist "%OLD_DLL%" del /q "%OLD_DLL%" 2>nul
if exist "%TARGET_DLL%" (
  del /q "%TARGET_DLL%" 2>nul
  if exist "%TARGET_DLL%" (
    echo [INFO] Existing DLL is currently loaded by SF6; staging hot-swap rename to .old...
    move /y "%TARGET_DLL%" "%OLD_DLL%" >nul
  )
)

echo Building sf6_toolkit_audio.dll (XAudio2)...
cl /nologo /O2 /MT /EHsc /std:c++17 /W3 /D_CRT_SECURE_NO_WARNINGS /LD ^
  "%SCRIPT_DIR%sf6_toolkit_audio.cpp" ^
  /Fo"%SCRIPT_DIR%sf6_toolkit_audio.obj" ^
  /Fe"%TARGET_DLL%" ^
  ole32.lib

if errorlevel 1 (
  echo [ERROR] Build failed!
  exit /b 1
)

del /q "%SCRIPT_DIR%sf6_toolkit_audio.obj" 2>nul
del /q "%OUT_DIR%\sf6_toolkit_audio.lib" 2>nul
del /q "%OUT_DIR%\sf6_toolkit_audio.exp" 2>nul

echo [OK] Built "%TARGET_DLL%"
exit /b 0
