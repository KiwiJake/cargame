@echo off
rem Backs the project up to GitHub: commits every change and pushes it. Run it whenever you want a backup.
rem First time only: set the repository up as described in the steps I gave you (git init, remote add origin, first push).
cd /d "%~dp0"

git add -A

rem Safety: never commit secrets or the live database.
git diff --cached --name-only | findstr /i /r "^\.env$ \.db$ \.db-wal$ \.db-shm$ session\.key" >nul
if not errorlevel 1 (
  echo.
  echo STOP: a secret or database file was about to be committed. Nothing was pushed.
  git reset >nul
  pause
  exit /b 1
)

git commit -m "Backup %date% %time%"
git push
echo.
echo Done.
pause
