# Enrolls project folders. Without -Apply it only prints a preview and changes nothing.
#   .\Add-ClaudeReplicaProject.ps1 -Path "C:\...\misc stuff"            preview one folder
#   .\Add-ClaudeReplicaProject.ps1 -Path "C:\...\misc stuff" -Apply     enroll it (only after the user approved the preview)
#   .\Add-ClaudeReplicaProject.ps1 -All                                  preview every folder Claude Code has been used in
#   .\Add-ClaudeReplicaProject.ps1 -All -Apply                           enroll them all, and turn on auto-enroll so the
#                                                                        nightly backup adds new project folders too
#   .\Add-ClaudeReplicaProject.ps1 -All -Apply -NoAutoEnroll             enroll them all, but don't add new ones later
#   .\Add-ClaudeReplicaProject.ps1 -All -Skip "C:\...\a","C:\...\b"      leave these out (now and for auto-enroll)
param([string]$Path, [string]$Name, [string[]]$ExcludeDirs, [switch]$All, [string[]]$Skip, [switch]$NoAutoEnroll, [switch]$Apply)
Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force

if (-not $All) {
    if (-not $Path) { throw 'Give -Path "<folder>" for one project, or -All for every folder Claude Code has been used in.' }
    $r = Get-EnrollmentReport -Path $Path -Name $Name -ExcludeDirs $ExcludeDirs
    Write-Output $r.Report
    Write-Output ''
    if (-not $r.Ok) { Write-Output 'NOT ENROLLED.'; exit 1 }
    if (-not $Apply) { Write-Output 'PREVIEW ONLY - nothing was changed. Re-run with -Apply after the user approves.'; exit 0 }
    Add-ReplicaProject $r.Project
    Write-Output "ENROLLED '$($r.Project.name)'. It will be included in the next backup."
    exit 0
}

# ----- every Claude project folder at once -----
$skipFull = @($Skip | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') })
if ($skipFull.Count -and $Apply) {
    $s = Read-Settings
    $s.autoEnrollSkip = @(@($s.autoEnrollSkip) + @($skipFull | ForEach-Object { ConvertTo-PortablePath $_ }) | Select-Object -Unique)
    Save-Settings $s
}
$folders = @(Find-ClaudeProjectFolders | Where-Object { -not ($skipFull -contains $_.Path) })
$new = @($folders | Where-Object { $_.Status -eq 'new' })

Write-Output "CLAUDE PROJECT FOLDERS FOUND: $($folders.Count + $skipFull.Count)  (new: $($new.Count))"
foreach ($f in ($folders | Where-Object { $_.Status -ne 'new' })) { Write-Output ("   {0,-9} {1}  - {2}" -f $f.Status, $f.Path, $f.Reason) }
foreach ($f in $skipFull) { Write-Output ("   {0,-9} {1}  - {2}" -f 'skipped', $f, 'left out with -Skip') }
Write-Output ''

$reports = @()
foreach ($f in $new) {
    $r = Get-EnrollmentReport -Path $f.Path
    $reports += $r
    Write-Output ('=' * 80)
    Write-Output $r.Report
    Write-Output ''
}
$ok = @($reports | Where-Object { $_.Ok })
Write-Output ('=' * 80)
Write-Output "READY TO ENROLL: $($ok.Count) project(s)."

if (-not $Apply) {
    Write-Output "PREVIEW ONLY - nothing was changed. Re-run with -All -Apply after the user approves$(if (-not $NoAutoEnroll) { ' (this also turns on auto-enroll for new project folders)' })."
    exit 0
}
foreach ($r in $ok) { Add-ReplicaProject $r.Project; Write-Output "ENROLLED '$($r.Project.name)'  ($($r.Project.path))" }
$s = Read-Settings
$s.autoEnroll = -not $NoAutoEnroll
Save-Settings $s
Write-Output "Auto-enroll is $(if ($s.autoEnroll) { 'ON: the nightly backup adds new Claude project folders by itself' } else { 'OFF' })."
Write-Output 'They will be included in the next backup.'
