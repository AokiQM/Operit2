$ErrorActionPreference = "Stop"

$runtimeDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$downloadsDir = Join-Path $runtimeDir "downloads"
$sourcesDir = Join-Path $runtimeDir "sources"

New-Item -ItemType Directory -Force -Path $downloadsDir | Out-Null
New-Item -ItemType Directory -Force -Path $sourcesDir | Out-Null

$items = @(
    @{
        Name = "busybox-1.38.0"
        Url = "https://api.github.com/repos/AokiQM/busybox_mirror/tarball/refs/tags/1_38_0"
        Mirrors = @(
            "https://api.github.com/repos/vda-linux/busybox_mirror/tarball/refs/tags/1_38_0"
        )
        Archive = "busybox-src.tgz"
        Sha256 = ""
        Extracted = "busybox-1.38.0"
    },
    @{
        Name = "termux-proot-v5.1.107.78"
        Url = "https://github.com/termux/proot/archive/refs/tags/v5.1.107.78.tar.gz"
        Mirrors = @(
            "https://codeload.github.com/termux/proot/tar.gz/refs/tags/v5.1.107.78"
        )
        Archive = "termux-proot-v5.1.107.78.tar.gz"
        Sha256 = "F3377BA49DCD833370420C34C5081B4C243ECBB85B2A9881A4F4586012599AFA"
        Extracted = "proot-5.1.107.78"
    },
    @{
        Name = "talloc-2.4.3"
        Url = "https://www.samba.org/ftp/talloc/talloc-2.4.3.tar.gz"
        Mirrors = @(
            "https://download.samba.org/pub/samba/stable/talloc-2.4.3.tar.gz",
            "https://www.samba.org/ftp/talloc/talloc-2.4.3.tar.gz"
        )
        Archive = "talloc-2.4.3.tar.gz"
        Sha256 = "DC46C40B9F46BB34DD97FE41F548B0E8B247B77A918576733C528E83ABD854DD"
        Extracted = "talloc-2.4.3"
    },
    @{
        Name = "bash-5.2.37"
        Url = "https://ftp.gnu.org/gnu/bash/bash-5.2.37.tar.gz"
        Mirrors = @(
            "https://mirrors.kernel.org/gnu/bash/bash-5.2.37.tar.gz"
        )
        Archive = "bash-5.2.37.tar.gz"
        Sha256 = "9599B22ECD1D5787AD7D3B7BF0C59F312B3396D1E281175DD1F8A4014DA621FF"
        Extracted = "bash-5.2.37"
    }
)

function Get-RemoteFile {
    param(
        [string]$Url,
        [string[]]$Mirrors,
        [string]$OutFile
    )

    $allUrls = @($Url) + @($Mirrors)
    $lastError = $null
    $ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    $reqHeaders = @{
        "Accept"  = "*/*"
        "Referer" = "https://frippery.org/busybox/"
    }

    foreach ($candidate in $allUrls) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        for ($attempt = 1; $attempt -le 5; $attempt++) {
            try {
                Write-Host "  fetching $candidate (attempt $attempt)"
                Invoke-WebRequest -Uri $candidate -OutFile $OutFile -TimeoutSec 240 -MaximumRedirection 10 -UserAgent $ua -Headers $reqHeaders
                $size = (Get-Item -LiteralPath $OutFile).Length
                if ($size -gt 0) { return }
                throw "downloaded file is empty"
            } catch {
                $lastError = $_
                Write-Host "  attempt failed: $($_.Exception.Message)"
                if (Test-Path -LiteralPath $OutFile) {
                    Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue
                }
                Start-Sleep -Seconds (3 * $attempt)
            }
        }
    }

    throw "all download attempts failed for $Url : $lastError"
}

$vendorDir = Join-Path $runtimeDir "vendor"

foreach ($item in $items) {
    $archivePath = Join-Path $downloadsDir $item.Archive
    $vendored = Join-Path $vendorDir $item.Archive
    if (Test-Path -LiteralPath $vendored) {
        Write-Host "Using vendored archive for $($item.Name)"
        Copy-Item -LiteralPath $vendored -Destination $archivePath -Force
    } else {
        Write-Host "Downloading $($item.Name)"
        Get-RemoteFile -Url $item.Url -Mirrors $item.Mirrors -OutFile $archivePath
    }
    if (-not [string]::IsNullOrWhiteSpace($item.Sha256)) {
        $actualSha256 = (Get-FileHash -Algorithm SHA256 -Path $archivePath).Hash.ToUpperInvariant()
        if ($actualSha256 -ne $item.Sha256) {
            throw "$($item.Archive) SHA256 mismatch: $actualSha256"
        }
    }

    $extractPath = Join-Path $sourcesDir $item.Extracted
    if (Test-Path $extractPath) {
        Remove-Item -LiteralPath $extractPath -Recurse -Force
    }

    $stagingDir = Join-Path $downloadsDir ("staging-" + $item.Name)
    if (Test-Path $stagingDir) { Remove-Item -LiteralPath $stagingDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $stagingDir | Out-Null
    tar -xf $archivePath -C $stagingDir

    $entries = @(Get-ChildItem -LiteralPath $stagingDir)
    if ($entries.Count -eq 1 -and $entries[0].PSIsContainer) {
        Move-Item -LiteralPath $entries[0].FullName -Destination $extractPath
    } else {
        Move-Item -LiteralPath $stagingDir -Destination $extractPath
    }
    if (Test-Path $stagingDir) { Remove-Item -LiteralPath $stagingDir -Recurse -Force -ErrorAction SilentlyContinue }
}
