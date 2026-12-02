@echo off
REM Run the project's automated tests (tools/test_*.gd, validate_anims.gd).
REM Usage:
REM   run_tests.bat                 headless suite (CI-safe)
REM   run_tests.bat --all           headless suite + windowed tests (opens game windows)
REM   run_tests.bat test_camp ...   only the named tests (headless)
REM Logs: tmp\test-logs\<name>.log   Exit code: 0 = all passed, 1 = at least one failed.
REM Godot path: GODOT environment variable (Godot 4.7.2-stable, standard build, console exe).

setlocal enabledelayedexpansion
if "%GODOT%"=="" set "GODOT=D:\ChungPX3\Setups\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%GODOT%" (
  echo [ERROR] Godot not found: %GODOT%
  echo Set the GODOT environment variable to your Godot 4.7.2 console executable.
  exit /b 1
)

set "HEADLESS=validate_anims test_phase5_6 test_room_entry test_tuning test_camp test_phase4 test_anim_suite"
set "WINDOWED=test_armor test_weapons test_garrison test_fireteam test_tactical_board"
set "FIXED_FPS=test_anim_suite"

pushd "%~dp0"
if not exist tmp\test-logs mkdir tmp\test-logs

echo Updating Godot import/class cache...
"%GODOT%" --headless --path . --import >nul 2>&1

set "FAIL=0"
set "FAILED="
set "MODE=headless"
set "LIST=%HEADLESS%"
if /i "%~1"=="--all" (
  set "LIST=%HEADLESS% %WINDOWED%"
) else if not "%~1"=="" (
  set "LIST=%*"
)

for %%T in (%LIST%) do (
  set "FLAGS=--headless"
  for %%W in (%WINDOWED%) do if /i "%%T"=="%%W" if /i "%~1"=="--all" set "FLAGS="
  REM --fixed-fps only where the test expects it (test_camp fails with it: navmesh sync after bake).
  for %%F in (%FIXED_FPS%) do if /i "%%T"=="%%F" set "FLAGS=!FLAGS! --fixed-fps 60"
  echo === %%T !FLAGS! ===
  "%GODOT%" !FLAGS! --path . --script res://tools/%%T.gd > tmp\test-logs\%%T.log 2>&1
  if errorlevel 1 (
    echo [FAIL] %%T  ^(see tmp\test-logs\%%T.log^)
    set "FAIL=1"
    set "FAILED=!FAILED! %%T"
  ) else (
    echo [PASS] %%T
  )
)

REM Python analysis tests (tools/analysis); skipped with a warning when python is not installed.
if "%~1"=="" (
  where python >nul 2>&1
  if errorlevel 1 (
    echo [WARN] python not found - skipping tools/analysis unit tests
  ) else (
    echo === python unittest tools/analysis ===
    python -m unittest discover -s tools/analysis -p "test_*.py" > tmp\test-logs\python_analysis.log 2>&1
    if errorlevel 1 (
      echo [FAIL] python_analysis  ^(see tmp\test-logs\python_analysis.log^)
      set "FAIL=1"
      set "FAILED=!FAILED! python_analysis"
    ) else (
      echo [PASS] python_analysis
    )
  )
)

popd
echo.
if "%FAIL%"=="0" (echo ALL PASSED) else (echo FAILED:%FAILED%)
exit /b %FAIL%
