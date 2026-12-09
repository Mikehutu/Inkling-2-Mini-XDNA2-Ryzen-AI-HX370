# Cleanly stop trihelix.exe and release all RAM/CPU.
$procs = Get-Process -Name "trihelix" -ErrorAction SilentlyContinue
if ($procs) {
    $procs | Stop-Process -Force
    Write-Host "[recipe] Stopped trihelix.exe (PID: $($procs.Id -join ', '))."
} else {
    Write-Host "[recipe] trihelix.exe is not running."
}
