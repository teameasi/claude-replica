# Registers the nightly backup (default 2:00 AM). Runs as you, only while you're signed in (locked screen is fine),
# catches up at next sign-in if the PC was off, and wakes the PC from sleep.
param([string]$At = '2:00 AM')
$sync = Join-Path $PSScriptRoot 'Sync-ClaudeReplica.ps1'
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$sync`""
$trigger = New-ScheduledTaskTrigger -Daily -At $At
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -WakeToRun -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
            -ExecutionTimeLimit (New-TimeSpan -Hours 2) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId (whoami) -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName 'Claude Replica Backup' -Description 'Encrypted backup of Claude projects, memory and settings to GitHub (claude-replica).' `
    -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
$i = Get-ScheduledTask -TaskName 'Claude Replica Backup' | Get-ScheduledTaskInfo
Write-Output "Registered 'Claude Replica Backup'. Next run: $($i.NextRunTime)"
