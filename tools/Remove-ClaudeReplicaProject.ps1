# Stops backing up a project. Its files are removed from the next backup (older backups keep them in git history).
param([Parameter(Mandatory)][string]$Name)
Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force
Remove-ReplicaProject $Name
Write-Output "Removed '$Name' from the backup list. Run Sync-ClaudeReplica.ps1 to apply."
