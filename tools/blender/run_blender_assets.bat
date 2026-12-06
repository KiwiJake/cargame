@echo off
rem Builds the NZDriving sign models, road pictures and preview pictures in Blender,
rem without opening Blender's window.
rem
rem   run_blender_assets.bat            signs, roads and previews
rem   run_blender_assets.bat car        the experimental smoothed copy of the coupe
rem   run_blender_assets.bat person     the smooth body of the walking / driving person
rem   run_blender_assets.bat signals    traffic lights and shop lamps
rem   run_blender_assets.bat lamps      the rounded street lamp
rem   run_blender_assets.bat roadkit    manhole covers, drain grates and cat's eyes
rem   run_blender_assets.bat smooth     the street lamp and the coupe (with rounded mirrors)
rem
rem If Blender is somewhere else, set BLENDER_EXE first, for example:
rem   set BLENDER_EXE=D:\Apps\Blender 5.2\blender.exe

setlocal
set WHAT=%1
if "%WHAT%"=="" set WHAT=all

if "%BLENDER_EXE%"=="" (
  for /d %%D in ("%ProgramFiles%\Blender Foundation\Blender 5.*") do set "BLENDER_EXE=%%D\blender.exe"
)
if "%BLENDER_EXE%"=="" (
  echo Could not find Blender 5.x in "%ProgramFiles%\Blender Foundation".
  echo Set BLENDER_EXE to the full path of blender.exe and run this again.
  exit /b 2
)
if not exist "%BLENDER_EXE%" (
  echo "%BLENDER_EXE%" does not exist.
  exit /b 2
)

set HERE=%~dp0
"%BLENDER_EXE%" --background --python "%HERE%build_assets.py" -- --what %WHAT% --project "%HERE%..\.."
echo.
echo Blender finished with code %ERRORLEVEL%. Look for PASS and FAIL lines above.
exit /b %ERRORLEVEL%
