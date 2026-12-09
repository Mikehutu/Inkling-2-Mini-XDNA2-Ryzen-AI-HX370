# Start the Inkling-2-Mini OpenAI-compatible server (TriHelix v1.0.0).
# Zero-config: env vars override optional recipe.conf; auto-downloads TriHelix
# and missing .xdna weights from Hugging Face (no Python required).
# Usage: .\start.ps1 [-Foreground]

param([switch]$Foreground)

$ErrorActionPreference = "Stop"
$RepoRoot = $PSScriptRoot
$ConfFile = Join-Path $RepoRoot "recipe.conf"
$LogFile = Join-Path $RepoRoot ".serve.log"
$ErrFile = Join-Path $RepoRoot ".serve.err.log"
$PidFile = Join-Path $RepoRoot ".serve.pid"

# 1. Load optional recipe.conf ONLY for variables not already set in the caller's environment
if (Test-Path $ConfFile) {
    Get-Content $ConfFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#")) {
            $idx = $line.IndexOf("=")
            if ($idx -gt 0) {
                $k = $line.Substring(0, $idx).Trim()
                $v = $line.Substring($idx + 1).Trim().Trim('"').Trim("'")
                if (-not [System.Environment]::GetEnvironmentVariable($k, "Process")) {
                    [System.Environment]::SetEnvironmentVariable($k, $v, "Process")
                }
            }
        }
    }
}

function Get-Cfg($names, $default) {
    foreach ($n in $names) {
        $v = [System.Environment]::GetEnvironmentVariable($n, "Process")
        if ($v) { return $v }
    }
    return $default
}

$HostAddr = Get-Cfg @("HOST", "TRIHELIX_HOST", "ZIG_XDNA_HOST") "0.0.0.0"
$Port = Get-Cfg @("PORT", "TRIHELIX_PORT", "ZIG_XDNA_PORT") "8080"
$ModelDir = Get-Cfg @("MODEL_DIR") (Join-Path $RepoRoot "models\inkling-2-mini")
$HfRepo = Get-Cfg @("HF_REPO") "hutubros-lab/Inkling-2-Mini-XDNA2"
$AutoDownload = Get-Cfg @("AUTO_DOWNLOAD") "1"
$ReleaseUrl = Get-Cfg @("TRIHELIX_RELEASE_URL") "https://github.com/Mikehutu/trihelix/releases/download/v1.0.0/trihelix-win-x64.zip"
$UseDflash = Get-Cfg @("DFLASH") "1"
$env:TRIHELIX_THREADS = Get-Cfg @("THREADS", "TRIHELIX_THREADS") "8"
if ($env:TRIHELIX_DFLASH_MAX_W) {
    $env:TRIHELIX_DFLASH_MAX_W = $env:TRIHELIX_DFLASH_MAX_W
}

# 2. Check if already running on this specific PORT
try {
    $resp = Invoke-RestMethod -Uri "http://127.0.0.1:${Port}/health" -TimeoutSec 1
    if ($resp.engine -eq "trihelix" -or $resp.engine -eq "zig-xdna") {
        Write-Host "[recipe] Already running at http://127.0.0.1:${Port} -> $($resp | ConvertTo-Json -Compress)"
        exit 0
    }
} catch {}

# 3. Check Microsoft Visual C++ 2015-2022 Redistributable (required by hrx.dll)
$VcDll = Join-Path $env:SystemRoot "System32\vcruntime140_1.dll"
if (-not (Test-Path $VcDll)) {
    Write-Warning "Missing Microsoft Visual C++ 2015-2022 Redistributable (x64): $VcDll"
    if ((Get-Command winget -ErrorAction SilentlyContinue) -and ($env:AUTO_INSTALL_VCREDIST -eq "1")) {
        Write-Host "[recipe] Installing Microsoft.VCRedist.2015+.x64 via winget..."
        & winget install -e --id Microsoft.VCRedist.2015+.x64 --accept-package-agreements --accept-source-agreements
    } else {
        Write-Error "Install it with: winget install -e --id Microsoft.VCRedist.2015+.x64 (or set AUTO_INSTALL_VCREDIST=1) and re-run .\start.ps1"
        exit 1
    }
}

# 4. Auto-discover or auto-download TriHelix engine binary
$Exe = Get-Cfg @("TRIHELIX_BIN", "ZIG_XDNA_EXE") ""
if (-not $Exe) {
    $cands = @(
        (Join-Path $RepoRoot "bin\trihelix.exe"),
        (Join-Path $RepoRoot "bin\zig-xdna.exe")
    )
    if ($env:TRIHELIX_HOME) {
        $cands += (Join-Path $env:TRIHELIX_HOME "bin\trihelix.exe")
    }
    foreach ($cand in $cands) {
        if ($cand -and (Test-Path $cand)) { $Exe = $cand; break }
    }
}

if (-not $Exe -and $AutoDownload -eq "1") {
    Write-Host "[recipe] Downloading TriHelix v1.0.0 runtime from $ReleaseUrl..."
    $TmpZip = Join-Path $env:TEMP "trihelix-win-x64-$([guid]::NewGuid().ToString('N')).zip"
    try {
        $ghTok = Get-Cfg @("GH_TOKEN", "GITHUB_TOKEN") ""
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            if ($ghTok) {
                & curl.exe -fL --progress-bar -H "Authorization: Bearer $ghTok" "$ReleaseUrl" -o "$TmpZip"
            } else {
                & curl.exe -fL --progress-bar "$ReleaseUrl" -o "$TmpZip"
            }
            if ($LASTEXITCODE -ne 0) { throw "curl.exe failed with exit code $LASTEXITCODE" }
        } else {
            $headers = @{}
            if ($ghTok) { $headers["Authorization"] = "Bearer $ghTok" }
            Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $ReleaseUrl -OutFile $TmpZip
        }
        Expand-Archive -Path $TmpZip -DestinationPath $RepoRoot -Force
    } finally {
        Remove-Item -Force -ErrorAction SilentlyContinue $TmpZip
    }
    if (Test-Path (Join-Path $RepoRoot "bin\trihelix.exe")) {
        $Exe = Join-Path $RepoRoot "bin\trihelix.exe"
    }
}

if (-not $Exe) {
    Write-Error "Engine binary not found. Set TRIHELIX_BIN or re-run with AUTO_DOWNLOAD=1."
    exit 1
}

function Fetch-HfFile($fname) {
    New-Item -ItemType Directory -Force -Path $ModelDir | Out-Null
    $dest = Join-Path $ModelDir $fname
    Write-Host "[recipe] Downloading $fname from $HfRepo -> $ModelDir..."
    if (Get-Command hf -ErrorAction SilentlyContinue) {
        & hf download $HfRepo $fname --local-dir $ModelDir
        if ($LASTEXITCODE -eq 0 -and (Test-Path $dest)) { return }
    } elseif (Get-Command huggingface-cli -ErrorAction SilentlyContinue) {
        & huggingface-cli download $HfRepo $fname --local-dir $ModelDir
        if ($LASTEXITCODE -eq 0 -and (Test-Path $dest)) { return }
    }

    $url = "https://huggingface.co/$HfRepo/resolve/main/$fname"
    $part = "$dest.part"
    if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
        if ($env:HF_TOKEN) {
            & curl.exe -fL -C - --progress-bar -H "Authorization: Bearer $($env:HF_TOKEN)" "$url" -o "$part"
        } else {
            & curl.exe -fL -C - --progress-bar "$url" -o "$part"
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Failed to download $fname from $url (exit $LASTEXITCODE)"
            exit 1
        }
        Move-Item -Force "$part" "$dest"
    } else {
        $headers = @{}
        if ($env:HF_TOKEN) { $headers["Authorization"] = "Bearer $($env:HF_TOKEN)" }
        Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $url -OutFile $part
        Move-Item -Force "$part" "$dest"
    }
}

# 5. Auto-discover or auto-download models
$ModelFile = Get-Cfg @("INKLING2_MODEL") (Join-Path $ModelDir "Inkling-2-Mini-v2.xdna")
if (-not (Test-Path $ModelFile)) {
    if ($AutoDownload -eq "1") {
        Write-Host "[recipe] First-time setup: downloading Inkling-2-Mini .xdna weights (~17.8 GB)..."
        Fetch-HfFile "Inkling-2-Mini-v2.xdna"
    } else {
        Write-Error "Missing model $ModelFile"
        exit 1
    }
}

$DflashArg = "none"
if ($UseDflash -eq "1") {
    $DflashFile = Join-Path $ModelDir "Inkling-2-Mini-DFlash2.xdna"
    if (-not (Test-Path $DflashFile) -and $AutoDownload -eq "1") {
        Fetch-HfFile "Inkling-2-Mini-DFlash2.xdna"
    }
    if (Test-Path $DflashFile) { $DflashArg = $DflashFile }
}

$NpuDir = Get-Cfg @("TRIHELIX_UNIV_B4_DIR", "ZIG_XDNA_UNIV_B4_DIR") "cpu"

if ($Foreground) {
    & $Exe serve-inkling2 $NpuDir $ModelFile $DflashArg $Port $HostAddr
    exit $LASTEXITCODE
}

Write-Host "[recipe] Starting Inkling-2-Mini (TriHelix / Zen 5 VNNI) on ${HostAddr}:${Port} (log: $LogFile)..."
$proc = Start-Process -FilePath $Exe `
    -ArgumentList "serve-inkling2", "`"$NpuDir`"", "`"$ModelFile`"", "`"$DflashArg`"", $Port, $HostAddr `
    -WindowStyle Hidden `
    -PassThru `
    -RedirectStandardOutput $LogFile `
    -RedirectStandardError $ErrFile
$proc.Id | Out-File -FilePath $PidFile -Encoding ascii

for ($i = 0; $i -lt 45; $i++) {
    try {
        $resp = Invoke-RestMethod -Uri "http://127.0.0.1:${Port}/health" -TimeoutSec 1
        Write-Host "[recipe] READY at http://127.0.0.1:${Port}/v1 -> $($resp | ConvertTo-Json -Compress)"
        Write-Host "[recipe] Test: curl.exe -s http://127.0.0.1:${Port}/v1/chat/completions -H `"Content-Type: application/json`" -d `"{```"model```":```"inkling-2-mini```",```"messages```":[{```"role```":```"user```",```"content```":```"Hello!```"}],```"max_tokens```":64}`""
        Write-Host "[recipe] Stop anytime with: .\stop.ps1"
        exit 0
    } catch {
        Start-Sleep -Seconds 1
    }
}

Write-Error "[recipe] Timed out waiting for /health on port ${Port}. Check $LogFile"
exit 1
