@echo off
setlocal
set "TEMP=D:\Trade-Build\temp"
set "TMP=%TEMP%"
if not exist "%TEMP%\" mkdir "%TEMP%"
if not exist "%TEMP%\" goto failed
powershell.exe -NoProfile -File "%~dp0tool\build-on-d.ps1"
if errorlevel 1 goto failed
echo Trade is running on Pixel_7.
pause
exit /b 0
:failed
echo Build or launch stopped. See the error above.
pause
exit /b 1
