@echo off
REM Quick launch: Camp Raid campaign (SWAT RaidCommander) in a window.
REM Usage: run_campaign.bat                  (double-click also works)
REM Override Godot path: set GODOT=C:\path\to\Godot_console.exe
REM Doctrine: res://training/baseline_doctrine.tres by default (same as the evals);
REM   other file: run_campaign.bat -- --doctrine=res://training/best_doctrine.tres
REM In game: 1-4 preset, Space start live, R reseed, T overlay, V vision, H roofs, G alert, Tab demo range.

setlocal
if "%GODOT%"=="" set "GODOT=D:\ChungPX3\Setups\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

if not exist "%GODOT%" (
  echo [ERROR] Godot not found: %GODOT%
  echo Set the GODOT environment variable to your Godot executable.
  pause
  exit /b 1
)

REM Project root = folder of this script.
pushd "%~dp0"

REM Refresh Godot's class cache when any .gd is newer than it (e.g. after git pull adds new class_name).
powershell -NoProfile -Command "$c='.godot\global_script_class_cache.cfg'; if(!(Test-Path $c)){exit 1}; $t=(Get-Item $c).LastWriteTime; if(Get-ChildItem -Recurse -Filter *.gd -Path scripts,tools | Where-Object {$_.LastWriteTime -gt $t} | Select-Object -First 1){exit 1}; exit 0"
if errorlevel 1 (
  echo Updating Godot import/class cache...
  "%GODOT%" --headless --path . --import >nul 2>&1
)

"%GODOT%" --path . res://scenes/camp_raid.tscn %*
set "RC=%ERRORLEVEL%"
popd

if not "%RC%"=="0" pause
exit /b %RC%
