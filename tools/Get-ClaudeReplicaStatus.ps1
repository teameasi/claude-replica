# Read-only summary: key, enrolled projects, last backup, scheduled task, warnings from the latest run.
Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force
$P = Get-ReplicaPaths
$cfg = Read-JsonFile $P.Config
$toolVer = git -C (Get-ToolRoot) log -1 --format='%h %cs' 2>$null
Write-Output "Tool:                     $(Get-ToolRoot)  ($toolVer)"
$vr = Get-VaultRoot
$vremote = git -C $vr remote get-url origin 2>$null
Write-Output "Vault:                    $vr  $(if (-not (Test-Path (Join-Path $vr '.git'))) { '(MISSING - run Setup-ClaudeReplica.ps1)' } elseif ($vremote) { "-> $vremote" } else { '(no GitHub remote)' })"
Write-Output "Recovery key set up:      $(if ($cfg -and $cfg.keyCheck) { 'yes' } else { 'NO - run Initialize-ClaudeReplicaKey.ps1 yourself' })"
Write-Output "Key stored on this PC:    $(if (Test-Path $P.Key) { 'yes (locked to your Windows login)' } else { 'no - restores here will ask for it' })"
$m = Read-Manifest
Write-Output "Enrolled projects ($(@($m.projects).Count)):"
foreach ($proj in $m.projects) { Write-Output "   - $($proj.name)   $($proj.path)" }
$st = Read-Settings
Write-Output "Auto-enroll:              $(if ($st.autoEnroll) { 'on (new Claude project folders are added at the next backup)' } else { 'off' })"
$notYet = @(Find-ClaudeProjectFolders | Where-Object { $_.Status -eq 'new' })
if ($notYet.Count) {
    Write-Output "Not backed up yet ($($notYet.Count)) - Claude was used here but the folder isn't enrolled:"
    foreach ($n in $notYet) { Write-Output "   - $($n.Path)" }
}
$s = Read-State
Write-Output "Last backup from this PC: $(if ($s.lastSyncUtc) { ([datetime]$s.lastSyncUtc).ToLocalTime() } else { 'never' })"
$ls = Read-JsonFile $P.LastSync
if ($ls) { Write-Output "Last backup on GitHub:    $($ls.machine), $($ls.timeUtc) UTC, $($ls.files) files" }
$t = Get-ScheduledTask -TaskName 'Claude Replica Backup' -ErrorAction SilentlyContinue
if ($t) {
    $i = $t | Get-ScheduledTaskInfo
    Write-Output "Scheduled task:           $($t.State), next run $($i.NextRunTime), last run $($i.LastRunTime) (result $($i.LastTaskResult))"
} else { Write-Output 'Scheduled task:           not registered' }
$log = Get-ChildItem $P.Logs -Filter 'sync-*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($log) {
    Write-Output "Latest run log:           $($log.FullName)"
    Get-Content $log.FullName | Where-Object { $_ -match '^(Backup complete|No activity|AUTO-ENROLLED|WARNING|ERROR)' } | ForEach-Object { Write-Output "   $_" }
}
