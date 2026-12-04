# Backs up all enrolled projects plus global Claude settings. Run by the 2 AM scheduled task, or on demand.
# Skips quietly when nothing changed. -Force overrides the other-machine safeguard: only use it when the user says so.
param([switch]$Force)
Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force
$P = Get-ReplicaPaths
New-Item -ItemType Directory -Force $P.Logs | Out-Null
$log = Join-Path $P.Logs ('sync-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
Start-Transcript -Path $log | Out-Null
$code = 0
try { Invoke-ReplicaSync -Force:$Force }
catch { Write-Output "ERROR: $($_.Exception.Message)"; $code = 1 }
finally {
    Stop-Transcript | Out-Null
    Get-ChildItem $P.Logs -Filter 'sync-*.log' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 60 | Remove-Item -Force
}
exit $code
