@echo off
rem Builds the native half of IsaacAccess with MSVC:
rem   isaacaccess_bridge.dll (x86, Lua C module; resolves the Lua API from the game at load time)
rem   SpeechHost.exe          (x64, Prism + miniaudio)
rem Output goes to ..\mod\IsaacAccess\bridge\ together with prism.dll.
setlocal
set ROOT=%~dp0
set OUT=%ROOT%..\mod\IsaacAccess\bridge
if not defined PRISM set PRISM=C:\Users\Nitropc\code\libs\prism\prism-windows-x64
set MA=%ROOT%third_party\miniaudio
set OBJ=%ROOT%obj
if not exist "%OUT%" mkdir "%OUT%"
if not exist "%OBJ%\x86" mkdir "%OBJ%\x86"
if not exist "%OBJ%\x64" mkdir "%OBJ%\x64"

for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set VS=%%i
if not defined VS ( echo MSVC not found & exit /b 1 )

rem ---- x86 bridge
call "%VS%\VC\Auxiliary\Build\vcvarsall.bat" x86 >nul || exit /b 1
cl /nologo /O2 /MT /W3 /LD /Fo"%OBJ%\x86\\" "%ROOT%bridge\isaacaccess_bridge.c" ^
   /Fe"%OUT%\isaacaccess_bridge.dll" /link user32.lib || exit /b 1
del "%OUT%\isaacaccess_bridge.lib" "%OUT%\isaacaccess_bridge.exp" 2>nul
endlocal & set VS=%VS%& set ROOT=%ROOT%& set OUT=%OUT%& set PRISM=%PRISM%& set MA=%MA%& set OBJ=%OBJ%

rem ---- x64 speech host
setlocal
call "%VS%\VC\Auxiliary\Build\vcvarsall.bat" x64 >nul || exit /b 1
cl /nologo /O2 /MT /W3 /I"%PRISM%\include" /I"%MA%" /Fo"%OBJ%\x64\\" "%ROOT%speechhost\speechhost.c" ^
   /Fe"%OUT%\SpeechHost.exe" /link /SUBSYSTEM:WINDOWS "%PRISM%\dynamic\release\lib\prism.lib" user32.lib shell32.lib ole32.lib || exit /b 1
copy /y "%PRISM%\dynamic\release\bin\prism.dll" "%OUT%\" >nul
endlocal
echo BUILD OK
