# Restores the backup. See RESTORE.md first.
#   .\Restore-ClaudeReplica.ps1                        full restore to the original locations (asks for the key on a new PC)
#   .\Restore-ClaudeReplica.ps1 -TargetRoot C:\temp\x  test restore into a scratch folder (changes nothing else)
#   .\Restore-ClaudeReplica.ps1 -Project "misc stuff"  restore one project only
# Existing files are never overwritten unless -Force is given.
param([string]$TargetRoot, [string[]]$Project, [switch]$Force)
Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force
Invoke-ReplicaRestore -TargetRoot $TargetRoot -Project $Project -Force:$Force
