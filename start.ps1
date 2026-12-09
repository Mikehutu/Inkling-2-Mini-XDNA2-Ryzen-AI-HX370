param(
    [string]$HostAddr = $(if ($env:HOST) { $env:HOST } else { "0.0.0.0" }),
    [int]$Port = $(if ($env:PORT) { [int]$env:PORT } else { 8080 }),
    [string]$ModelDir = $(if ($env:MODEL_DIR) { $env:MODEL_DIR } else { Join-Path $PSScriptRoot "models\inkling-2-mini" }),
    [string]$TrihelixBin = $(if ($env:TRIHELIX_BIN) { $env:TRIHELIX_BIN } else { Join-Path $PSScriptRoot "bin\trihelix.exe" })
)

$ModelXdna = Join-Path $ModelDir "Inkling-2-Mini-v2.xdna"
$UseDflash = if ($env:DFLASH -eq "0") { $false } else { $true }
$DflashXdna = if ($UseDflash -and (Test-Path (Join-Path $ModelDir "Inkling-2-Mini-DFlash2.xdna"))) { Join-Path $ModelDir "Inkling-2-Mini-DFlash2.xdna" } else { "none" }
$NpuDir = if ($env:ZIG_XDNA_UNIV_B4_DIR) { $env:ZIG_XDNA_UNIV_B4_DIR } else { "cpu" }
$env:TRIHELIX_THREADS = if ($env:TRIHELIX_THREADS) { $env:TRIHELIX_THREADS } else { "8" }

& $TrihelixBin serve-inkling2 $NpuDir $ModelXdna $DflashXdna $Port $HostAddr
