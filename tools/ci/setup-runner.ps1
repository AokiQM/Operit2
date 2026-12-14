#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
$repo = 'https://github.com/AokiQM/Operit2'
$runnerDir = 'C:\actions-runner'
$sdk = 'C:\Android\android-sdk'
Write-Host '=== [1/5] 安装 Chocolatey 和基础工具 (Python / Git / NASM / Ninja / CMake) ===' -ForegroundColor Cyan
if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
    Set-ExecutionPolicy Bypass -Scope Process -Force
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
    iex ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
    $env:Path = $env:Path + ';C:\ProgramData\chocolatey\bin'
}
choco install -y python312 git nasm ninja cmake --no-progress
$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
Write-Host '=== [2/5] 安装 Android SDK 命令行工具 ===' -ForegroundColor Cyan
$cmdline = Join-Path $sdk 'cmdline-tools\latest'
if (-not (Test-Path (Join-Path $cmdline 'bin\sdkmanager.bat'))) {
    New-Item -ItemType Directory -Force -Path (Join-Path $sdk 'cmdline-tools') | Out-Null
    $zip = Join-Path $env:TEMP 'cmdline-tools.zip'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip' -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath (Join-Path $sdk 'cmdline-tools\tmp') -Force
    Move-Item -Path (Join-Path $sdk 'cmdline-tools\tmp\cmdline-tools') -Destination $cmdline -Force
    Remove-Item -Path (Join-Path $sdk 'cmdline-tools\tmp') -Recurse -Force
}
[Environment]::SetEnvironmentVariable('ANDROID_HOME', $sdk, 'Machine')
[Environment]::SetEnvironmentVariable('ANDROID_SDK_ROOT', $sdk, 'Machine')
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$sdkmanager = Join-Path $cmdline 'bin\sdkmanager.bat'
$yes = 1..50 | ForEach-Object { 'y' }
$yes | & $sdkmanager --sdk_root=$sdk --licenses | Out-Null
& $sdkmanager --sdk_root=$sdk 'platform-tools' 'platforms;android-36' 'build-tools;36.0.0'
Write-Host '=== [3/5] 下载 GitHub Actions Runner ===' -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $runnerDir | Out-Null
$rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/actions/runner/releases/latest' -Headers @{ 'User-Agent' = 'operit-setup' }
$asset = $rel.assets | Where-Object { $_.name -match '^actions-runner-win-x64-.*\.zip$' } | Select-Object -First 1
$runnerZip = Join-Path $runnerDir 'runner.zip'
Invoke-WebRequest -UseBasicParsing -Uri $asset.browser_download_url -OutFile $runnerZip
Expand-Archive -Path $runnerZip -DestinationPath $runnerDir -Force
Write-Host '=== [4/5] 安装 runner 依赖 (.NET) ===' -ForegroundColor Cyan
$deps = Join-Path $runnerDir 'installdependencies.cmd'
if (-not (Test-Path $deps)) { $deps = Join-Path $runnerDir 'bin\installdependencies.cmd' }
if (Test-Path $deps) {
    & $deps
} else { Write-Host 'WARN: installdependencies.cmd not found, continuing' -ForegroundColor Yellow }
Write-Host '=== [5/5] 注册并启动 runner ===' -ForegroundColor Cyan
Write-Host '浏览器已打开 GitHub 的 runner 页面，把 Configure 那段里的 TOKEN（A 开头的一串）复制下来' -ForegroundColor Yellow
Start-Process 'https://github.com/AokiQM/Operit2/settings/actions/runners/new?runner_os=Windows&runner_arch=x64'
$token = Read-Host '把 TOKEN 粘到这里然后按回车'
$token = $token.Trim()
& (Join-Path $runnerDir 'config.cmd') --unattended --url $repo --token $token --name $env:COMPUTERNAME --labels windows,operit --work '_work'
if ($LASTEXITCODE -ne 0) { Write-Host '注册失败：请重新双击脚本、换一个新的 TOKEN 再试' -ForegroundColor Red; exit 1 }
Start-Process -FilePath (Join-Path $runnerDir 'run.cmd') -WorkingDirectory $runnerDir -WindowStyle Minimized
Write-Host ''
Write-Host '全部完成！屏幕上会有一个最小化的黑色窗口（runner），不要关它。' -ForegroundColor Green
Write-Host '回手机跟我说一声，我立刻派构建到你电脑上跑。' -ForegroundColor Green
Read-Host '按回车关闭'
