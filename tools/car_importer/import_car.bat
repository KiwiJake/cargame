@echo off
setlocal
echo NZDriving car importer
echo.
echo   1 = Inspect a car (report only)
echo   2 = Create PERMISSION.txt in a car folder
echo   3 = Import a car into the game project
echo   4 = Import the made-up test car
echo.
set /p CHOICE=Type 1, 2, 3 or 4 and press Enter: 
where py >nul 2>nul && (set PY=py) || (set PY=python)
if "%CHOICE%"=="4" (
  %PY% "%~dp0import_car.py" demo
  echo.
  pause
  exit /b
)
set /p CAR=Drag the car folder onto this window and press Enter: 
set CAR=%CAR:"=%
set CMD=
if "%CHOICE%"=="1" set CMD=inspect
if "%CHOICE%"=="2" set CMD=permission
if "%CHOICE%"=="3" set CMD=import
if not defined CMD (echo Unknown choice.& pause & exit /b 1)
%PY% "%~dp0import_car.py" %CMD% "%CAR%"
echo.
pause
