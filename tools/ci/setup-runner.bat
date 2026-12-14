@echo off
net session >nul 2>&1
if not errorlevel 1 goto elevated
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
exit /b
:elevated
set "PSBOOT=%TEMP%\operit-setup-runner.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; $p=Join-Path $env:TEMP 'operit-setup-runner.ps1'; $u=@('https://raw.githubusercontent.com/AokiQM/Operit2/main/tools/ci/setup-runner.ps1','https://ghproxy.net/https://raw.githubusercontent.com/AokiQM/Operit2/main/tools/ci/setup-runner.ps1','https://cdn.jsdelivr.net/gh/AokiQM/Operit2@main/tools/ci/setup-runner.ps1'); foreach ($x in $u) { try { Invoke-WebRequest -UseBasicParsing -Uri $x -OutFile $p -TimeoutSec 30; break } catch { } }; if (Test-Path $p) { & $p } else { Write-Host 'download failed, check network'; Read-Host 'enter to close' }"
