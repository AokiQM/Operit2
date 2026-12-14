@echo off
cd /d "C:\actions-runner"
if not exist "C:\actions-runner\run.cmd" (
  echo [ERROR] C:\actions-runner\run.cmd not found. Run setup-runner.bat first.
  pause
  exit /b 1
)
start "OperitRunner" /min /D "C:\actions-runner" cmd /k "C:\actions-runner\run.cmd"
echo Runner window started minimized. Do NOT close it.
timeout /t 3 >nul
