@echo off
setlocal EnableExtensions
title Forever Arcade: install games
echo.
echo  Forever Arcade: install games
echo  =============================
echo  Puts the games zip from the converter page ("ForeverArcade Games.zip") into your
echo  AddOns folder. Only the letter folders (ForeverArcade_Games_A, ForeverArcade_SNES_M...)
echo  are replaced; nothing else in AddOns is touched.
echo.

rem This file sits in AddOns\ForeverArcade, so AddOns is the folder above it.
set "ADDONS=%~dp0.."
for %%A in ("%ADDONS%") do set "ADDONS=%%~fA"
if not exist "%ADDONS%\ForeverArcade\ForeverArcade.toc" (
  echo  This file has to stay in your AddOns\ForeverArcade folder.
  pause
  exit /b 1
)

rem The zip: one dropped onto this file, else the newest "ForeverArcade Games*.zip" in Downloads.
set "ZIP="
if not "%~1"=="" set "ZIP=%~f1"
if defined ZIP goto havezip
set "DL="
for /f "tokens=2,*" %%A in ('reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" /v "{374DE290-123F-4565-9164-39C4925E467B}" 2^>nul ^| find "REG_"') do call set "DL=%%B"
if not defined DL set "DL=%USERPROFILE%\Downloads"
if not exist "%DL%\" set "DL=%USERPROFILE%\Downloads"
for /f "delims=" %%F in ('dir /b /a-d /o-d "%DL%\ForeverArcade Games*.zip" 2^>nul') do (
  set "ZIP=%DL%\%%F"
  goto havezip
)
echo  No "ForeverArcade Games.zip" in %DL%.
echo  Make one with the converter page first, or drag the zip onto this file.
pause
exit /b 1

:havezip
if not exist "%ZIP%" (
  echo  Can't find "%ZIP%".
  pause
  exit /b 1
)
echo  Games zip: %ZIP%
echo  AddOns:    %ADDONS%
echo.

rem Check the zip holds only letter folders before changing anything.
set "LIST=%TEMP%\ForeverArcade_install_list.txt"
tar -tf "%ZIP%" > "%LIST%" 2>nul
if errorlevel 1 (
  echo  That zip couldn't be read. Make it again with the converter page.
  del "%LIST%" 2>nul
  pause
  exit /b 1
)
findstr /r /v /c:"^ForeverArcade_Games_[A-Z0]/" /c:"^ForeverArcade_SNES_[A-Z0]/" "%LIST%" >nul
if not errorlevel 1 (
  echo  That zip has other things in it besides Forever Arcade letter folders, so nothing was changed.
  echo  Use the "ForeverArcade Games.zip" from the converter page.
  del "%LIST%" 2>nul
  pause
  exit /b 1
)
findstr /r /c:"\.toc$" "%LIST%" >nul
if errorlevel 1 (
  echo  That zip has no games in it, so nothing was changed.
  del "%LIST%" 2>nul
  pause
  exit /b 1
)
del "%LIST%" 2>nul

tasklist /fi "imagename eq Wow.exe" 2>nul | find /i "Wow.exe" >nul
if not errorlevel 1 (
  echo  WoW is running. That's fine, but you'll need to restart it to see the games.
  echo.
)

rem Replace the old letter folders with the new ones.
for /d %%D in ("%ADDONS%\ForeverArcade_Games_?" "%ADDONS%\ForeverArcade_SNES_?") do rd /s /q "%%~fD"
tar -xf "%ZIP%" -C "%ADDONS%"
if errorlevel 1 (
  echo.
  echo  Windows didn't let this write to your AddOns folder.
  echo  Right-click "Install games.bat" and choose "Run as administrator", or unzip it by hand.
  pause
  exit /b 1
)
set /a N=0
for /d %%D in ("%ADDONS%\ForeverArcade_Games_?" "%ADDONS%\ForeverArcade_SNES_?") do set /a N+=1
echo  Done: %N% letter folders installed. Restart WoW to see your games.
echo.
pause
