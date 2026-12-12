@echo off
rem Starts the game. Set GODOT to use another copy of Godot 4.7.2.
setlocal
if not defined GODOT set "GODOT=%USERPROFILE%\Apps\Godot\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT%" (
  echo Godot 4.7.2 was not found at "%GODOT%".
  pause
  exit /b 1
)
rem The first run prepares the project files that Git does not store.
if not exist "%~dp0.godot" "%GODOT%" --headless --path "%~dp0." --import
start "" "%GODOT%" --path "%~dp0."
