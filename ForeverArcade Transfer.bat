@echo off
setlocal EnableExtensions
title Forever Arcade Transfer
echo.
echo  Forever Arcade Transfer
echo  =======================
echo  Moves Forever Arcade, your converted games and your saves between PCs.
echo  Close World of Warcraft first: saves are only written when you log out.
echo.

set "WOW="
for %%P in ("%ProgramFiles(x86)%\World of Warcraft\_forever_" "%ProgramFiles%\World of Warcraft\_forever_" "C:\World of Warcraft\_forever_" "D:\World of Warcraft\_forever_" "C:\Games\World of Warcraft\_forever_" "D:\Games\World of Warcraft\_forever_") do (
  if not defined WOW if exist "%%~P\Interface" set "WOW=%%~P"
)
if not defined WOW (
  echo  Couldn't find WoW: Forever automatically.
  echo  In the Battle.net app, click the gear next to Play, choose Show in Explorer,
  echo  open the _forever_ folder and copy its path from the address bar.
  echo.
  set /p "WOW=  Paste the path to your _forever_ folder: "
)
set "WOW=%WOW:"=%"
if not exist "%WOW%\Interface" (
  echo  "%WOW%" doesn't look like the _forever_ folder.
  pause
  exit /b 1
)
echo  WoW: Forever folder: %WOW%

rem The transfer folder goes on your Desktop, never inside the addon folder.
rem Windows keeps the Desktop's real location in the registry (it moves into OneDrive
rem when OneDrive backs up the Desktop); this only reads that one value.
set "DESK="
for /f "tokens=2,*" %%A in ('reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" /v Desktop 2^>nul ^| find "REG_"') do set "DESK=%%B"
if defined DESK call set "DESK=%DESK%"
if not defined DESK set "DESK=%USERPROFILE%\Desktop"
if not exist "%DESK%\" set "DESK=%USERPROFILE%\Desktop"
set "PACK=%DESK%\ForeverArcade_Transfer"
echo.
echo   1  Export from this PC  (makes a ForeverArcade_Transfer folder on your Desktop)
echo   2  Import onto this PC  (from that folder)
echo.
set "CH="
set /p "CH=  Choose 1 or 2: "
if "%CH%"=="1" goto export
if "%CH%"=="2" goto import
echo  Nothing was changed.
pause
exit /b 0

:export
if /i "%~dp0"=="%PACK%\" (
  echo  This copy of the .bat is inside the ForeverArcade_Transfer folder. To export,
  echo  run the one in your AddOns\ForeverArcade folder instead.
  pause
  exit /b 1
)
if exist "%PACK%" (
  set "OK="
  set /p "OK=  A ForeverArcade_Transfer folder is already on your Desktop. Replace it? (Y/N): "
)
if exist "%PACK%" if /i not "%OK%"=="Y" ( echo  Nothing was changed. & pause & exit /b 0 )
if exist "%PACK%" rmdir /s /q "%PACK%"
mkdir "%PACK%\AddOns"
mkdir "%PACK%\WTF"
set "N=0"
rem Copies every ForeverArcade* addon folder, leaving out transfer folders and GitHub
rem Desktop's .git folder (that belongs to the clone on each PC).
for /d %%D in ("%WOW%\Interface\AddOns\ForeverArcade*") do if /i not "%%~nxD"=="ForeverArcade_Transfer" (
  echo    addon  %%~nxD
  robocopy "%%~fD" "%PACK%\AddOns\%%~nxD" /E /XD ForeverArcade_Transfer .git /R:1 /W:1 /NFL /NDL /NJH /NJS /NP >nul
  if errorlevel 8 echo           some files in %%~nxD could not be copied
  set "N=1"
)
if "%N%"=="0" echo    No Forever Arcade addons were found in this WoW folder.
for /d %%A in ("%WOW%\WTF\Account\*") do (
  if exist "%%~fA\SavedVariables\ForeverArcade.lua" (
    echo    saves  account %%~nxA
    mkdir "%PACK%\WTF\%%~nxA" 2>nul
    copy /Y "%%~fA\SavedVariables\ForeverArcade.lua" "%PACK%\WTF\%%~nxA\" >nul
  )
)
copy /Y "%~f0" "%PACK%\" >nul
echo.
echo  Done. The ForeverArcade_Transfer folder is on your Desktop:
echo    "%PACK%"
echo  Copy that folder to the other PC (USB stick, OneDrive, anything), run the
echo  "ForeverArcade Transfer.bat" inside it there and choose 2.
pause
exit /b 0

:import
rem Looks for the transfer folder next to this .bat, then in this .bat's own folder
rem (the copy Export puts inside it), then on the Desktop.
set "PACK="
if exist "%~dp0ForeverArcade_Transfer\AddOns\" set "PACK=%~dp0ForeverArcade_Transfer"
if not defined PACK if exist "%~dp0AddOns\" if exist "%~dp0WTF\" for %%I in ("%~dp0.") do set "PACK=%%~fI"
if not defined PACK if exist "%DESK%\ForeverArcade_Transfer\AddOns\" set "PACK=%DESK%\ForeverArcade_Transfer"
if not defined PACK (
  echo  Couldn't find a ForeverArcade_Transfer folder next to this file or on your Desktop.
  pause
  exit /b 1
)
echo  Importing from: "%PACK%"
set "DONE="
for /d %%A in ("%PACK%\WTF\*") do (
  if exist "%WOW%\WTF\Account\%%~nxA" (
    if not exist "%WOW%\WTF\Account\%%~nxA\SavedVariables" mkdir "%WOW%\WTF\Account\%%~nxA\SavedVariables"
    copy /Y "%%~fA\ForeverArcade.lua" "%WOW%\WTF\Account\%%~nxA\SavedVariables\" >nul
    echo    saves  account %%~nxA
    set "DONE=1"
  )
)
if defined DONE goto copyaddons
rem Account folder names differ on this PC: put the saves into every account found here.
set "SRC="
for /d %%A in ("%PACK%\WTF\*") do if not defined SRC set "SRC=%%~fA\ForeverArcade.lua"
if not defined SRC goto copyaddons
set "ANY="
for /d %%A in ("%WOW%\WTF\Account\*") do (
  if exist "%%~fA\SavedVariables" (
    copy /Y "%SRC%" "%%~fA\SavedVariables\" >nul
    echo    saves  account %%~nxA
    set "ANY=1"
  )
)
if not defined ANY (
  echo    Saves not copied: log into WoW: Forever once on this PC, quit, then run this again.
)
:copyaddons
rem The addon copy and the end of this file run as one block, so nothing breaks if the
rem copy replaces this very .bat (when it is run from the AddOns\ForeverArcade folder).
(
  for /d %%D in ("%PACK%\AddOns\*") do (
    echo    addon  %%~nxD
    xcopy "%%~fD" "%WOW%\Interface\AddOns\%%~nxD\" /E /I /Y /Q >nul
  )
  echo.
  echo  Done. Start WoW: Forever and type /arcade.
  pause
  exit /b 0
)
