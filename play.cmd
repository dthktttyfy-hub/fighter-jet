@echo off
rem Starts the game. Set GODOT to use another copy of Godot 4.7.2.
setlocal
if not defined GODOT set "GODOT=%USERPROFILE%\Apps\Godot\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT%" (
  echo Godot 4.7.2 was not found at "%GODOT%".
  pause
  exit /b 1
)
rem Bring the imported files up to date on every start. Git does not store them,
rem and a pull or branch switch can add models that an older import lacks.
rem When nothing changed this takes a few seconds.
echo Preparing the project files...
"%GODOT%" --headless --path "%~dp0." --import
if errorlevel 1 (
  echo Godot could not prepare the project files. Run "bash tools/check.sh" to see why.
  pause
  exit /b 1
)
start "" "%GODOT%" --path "%~dp0."
