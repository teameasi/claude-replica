# Enrolls a project folder. Without -Apply it only prints a preview and changes nothing.
#   .\Add-ClaudeReplicaProject.ps1 -Path "C:\...\misc stuff"            preview
#   .\Add-ClaudeReplicaProject.ps1 -Path "C:\...\misc stuff" -Apply     enroll (only after the user approved the preview)
param([Parameter(Mandatory)][string]$Path, [string]$Name, [string[]]$ExcludeDirs, [switch]$Apply)
Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force
$r = Get-EnrollmentReport -Path $Path -Name $Name -ExcludeDirs $ExcludeDirs
Write-Output $r.Report
Write-Output ''
if (-not $r.Ok) { Write-Output 'NOT ENROLLED.'; exit 1 }
if (-not $Apply) { Write-Output 'PREVIEW ONLY - nothing was changed. Re-run with -Apply after the user approves.'; exit 0 }
Add-ReplicaProject $r.Project
Write-Output "ENROLLED '$($r.Project.name)'. It will be included in the next backup."
