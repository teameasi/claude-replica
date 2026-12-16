# End-to-end test with a throwaway vault, key, Claude folder and projects. Never touches your real backup:
# it runs in its own PowerShell process and points every location at a scratch folder.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-EndToEnd.ps1
# Covers: enroll-all discovery, auto-enroll, subfolder history, files split into parts, unpushed commits and
# repos with no remote (git bundles), staged changes, and a full restore into a scratch folder.
param([string]$Sandbox = (Join-Path $HOME '.claude-replica-e2e'), [switch]$Keep)
$ErrorActionPreference = 'Stop'
if (Test-Path $Sandbox) { Remove-Item $Sandbox -Recurse -Force }
New-Item -ItemType Directory -Force $Sandbox | Out-Null
$env:LOCALAPPDATA = Join-Path $Sandbox 'local'
$env:CLAUDE_REPLICA_VAULT = Join-Path $Sandbox 'vault'
$env:CLAUDE_CONFIG_DIR = Join-Path $Sandbox 'claudehome'
$env:CLAUDE_REPLICA_PART_BYTES = 1MB
$tools = Join-Path (Split-Path $PSScriptRoot -Parent) 'tools'
Import-Module (Join-Path $tools 'ClaudeReplica.psm1') -Force

$script:fails = 0
function Check([string]$What, [bool]$Ok) { Write-Host ("  [{0}] {1}" -f $(if ($Ok) { 'PASS' } else { 'FAIL' }), $What) -ForegroundColor $(if ($Ok) { 'Green' } else { 'Red' }); if (-not $Ok) { $script:fails++ } }
function G { param([string]$Dir) $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { & git -C $Dir -c user.name=t -c user.email=t@t -c init.defaultBranch=main @args 2>$null } finally { $ErrorActionPreference = $eap } }
function New-History([string]$Folder, [string]$Cwd, [string]$Text = 'hello') {
    $d = Join-Path $env:CLAUDE_CONFIG_DIR ('projects\' + (Get-ClaudeProjectKey $Folder))
    New-Item -ItemType Directory -Force $d | Out-Null
    $line = [pscustomobject]@{ type = 'user'; cwd = $Cwd; message = $Text } | ConvertTo-Json -Compress
    Set-Content (Join-Path $d "$([guid]::NewGuid()).jsonl") $line -Encoding UTF8
    $d
}
function Get-FileHashHex([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }

Write-Host '== Building a fake setup'
# throwaway vault and key (NOT the user's recovery key)
New-Item -ItemType Directory -Force $env:CLAUDE_REPLICA_VAULT | Out-Null
G $env:CLAUDE_REPLICA_VAULT init -q | Out-Null
$master = New-MasterKey
Write-JsonFile (Get-ReplicaPaths).Config ([pscustomobject]@{ version = 1; keyCheck = (Get-KeyCheck $master) })
Save-StoredMasterKey $master

$work = Join-Path $Sandbox 'work'
# "projA other" is a separate folder whose history folder name starts like projA's subfolders' (...-projA-other)
$projA = Join-Path $work 'projA'; $projASub = Join-Path $projA 'sub'; $sibling = Join-Path $work 'projA other'
$projB = Join-Path $work 'projB'
foreach ($d in $projA, $projASub, $sibling, $projB) { New-Item -ItemType Directory -Force $d | Out-Null }
Set-Content (Join-Path $projA 'notes.txt') 'project A notes'
Set-Content (Join-Path $sibling 'other.txt') 'a different project'

$histA = New-History $projA $projA 'session in projA'
New-Item -ItemType Directory -Force (Join-Path $histA 'memory') | Out-Null
Set-Content (Join-Path $histA 'memory\MEMORY.md') '- a memory'
$big = Join-Path $histA 'big-session.jsonl'
$rnd = New-Object byte[] (3500KB); (New-Object Random 7).NextBytes($rnd); [IO.File]::WriteAllBytes($big, $rnd)
$histSub = New-History $projASub $projASub 'session started in projA\sub'
$histSibling = New-History $sibling $sibling 'session in the sibling folder'
New-History $work $work 'session in the parent folder' | Out-Null

# repo with a GitHub-like remote: pushed commit, then unpushed work
$remote = Join-Path $Sandbox 'remotes\r.git'
G $Sandbox init -q --bare $remote | Out-Null
$repoR = Join-Path $projB 'repoR'
G $Sandbox clone -q $remote $repoR | Out-Null
Set-Content (Join-Path $repoR 'a.txt') 'v1'; G $repoR add -A; G $repoR commit -q -m one; G $repoR push -q origin HEAD:main
Set-Content (Join-Path $repoR 'a.txt') 'v2 unpushed'; G $repoR commit -q -am two
Set-Content (Join-Path $repoR 'b.txt') 'unpushed file'; G $repoR add -A; G $repoR commit -q -m three
G $repoR checkout -q -b feature; Set-Content (Join-Path $repoR 'f.txt') 'feature work'; G $repoR add -A; G $repoR commit -q -m feat
G $repoR checkout -q main
Set-Content (Join-Path $repoR 'a.txt') 'v3 staged, not committed'; G $repoR add a.txt
Set-Content (Join-Path $repoR 'u.txt') 'untracked'
$headR = (G $repoR rev-parse HEAD); $featR = (G $repoR rev-parse feature)

# repo with no remote at all
$repoN = Join-Path $projB 'repoN'
New-Item -ItemType Directory -Force $repoN | Out-Null
G $repoN init -q | Out-Null
Set-Content (Join-Path $repoN 'n.txt') 'n1'; G $repoN add -A; G $repoN commit -q -m n1
Set-Content (Join-Path $repoN 'n.txt') 'n2'; G $repoN commit -q -am n2
$headN = (G $repoN rev-parse HEAD)
New-History $projB $projB 'session in projB' | Out-Null

Write-Host '== Discovery'
$found = @(Find-ClaudeProjectFolders)
$byPath = @{}; foreach ($f in $found) { $byPath[$f.Path] = $f }
Check 'projA is a new project' ($byPath[$projA].Status -eq 'new')
Check 'projA\sub is covered by projA, not a separate project' ($byPath[$projASub].Status -eq 'enrolled' -and $byPath[$projASub].Reason -like 'covered by*')
Check 'sibling "projA other" is its own project' ($byPath[$sibling].Status -eq 'new')
Check 'projB is a new project' ($byPath[$projB].Status -eq 'new')
Check 'parent folder holding several projects is skipped' ($byPath[$work].Status -eq 'skipped')

$hist = @(Get-ProjectHistoryDirs $projA | ForEach-Object { $_.FullName })
Check 'projA history includes its subfolder sessions' ($hist -contains $histSub)
Check 'projA history does NOT include the look-alike sibling' (-not ($hist -contains $histSibling))

Write-Host '== Enroll all'
$out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tools 'Add-ClaudeReplicaProject.ps1') -All
Check 'preview changes nothing' (@((Read-Manifest).projects).Count -eq 0)
Check 'preview reports unpushed commits saved as a bundle' (@($out | Where-Object { $_ -match 'repoR .*not on GitHub - saved in the backup as a git bundle' }).Count -eq 1)
Check 'preview reports the no-remote repo saved as a bundle' (@($out | Where-Object { $_ -match 'repoN .*NO REMOTE - saved in the backup as a git bundle' }).Count -eq 1)
$out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tools 'Add-ClaudeReplicaProject.ps1') -All -Apply
$names = @((Read-Manifest).projects | ForEach-Object { $_.name })
Check "enrolled projA, projA other, projB (got: $($names -join ', '))" ($names.Count -eq 3 -and $names -contains 'projA' -and $names -contains 'projA other' -and $names -contains 'projB')
Check 'auto-enroll turned on' ([bool](Read-Settings).autoEnroll)

Write-Host '== Backup'
$out = @(Invoke-ReplicaSync)
Check "backup completed ($($out[0]))" (@($out | Where-Object { $_ -like 'Backup complete*' }).Count -eq 1)
$idx = Read-Index
$bigEntry = $idx.GetEnumerator() | Where-Object { $_.Key -like '*big-session.jsonl' } | Select-Object -First 1
Check "big file stored in parts (parts: $($bigEntry.Value.parts))" ($bigEntry -and $bigEntry.Value.parts -eq 4)
Check 'repo bundles are in the backup' (@($idx.Keys | Where-Object { $_ -like 'p/*/b/*.bundle' }).Count -eq 2)
$out = @(Invoke-ReplicaSync)
Check 'second backup with no changes uploads nothing' (@($out | Where-Object { $_ -like 'No activity*' }).Count -eq 1)

Write-Host '== Auto-enroll and remove'
$projC = Join-Path $work 'projC'; New-Item -ItemType Directory -Force $projC | Out-Null; Set-Content (Join-Path $projC 'c.txt') 'c'
New-History $projC $projC 'new project' | Out-Null
$out = @(Invoke-ReplicaSync)
Check 'nightly backup auto-enrolled the new project' (@($out | Where-Object { $_ -like 'AUTO-ENROLLED: projC*' }).Count -eq 1)
Remove-ReplicaProject 'projC'
$out = @(Invoke-ReplicaSync)
Check 'a removed project is not auto-enrolled again' (-not @($out | Where-Object { $_ -like 'AUTO-ENROLLED*' }).Count -and -not (@((Read-Manifest).projects | Where-Object { $_.name -eq 'projC' }).Count))

Write-Host '== Restore into a scratch folder'
$target = Join-Path $Sandbox 'restore'
$out = @(Invoke-ReplicaRestore -TargetRoot $target)
Write-Host "  $($out -join "`n  ")"
function T([string]$p) { Join-Path (Join-Path $target 'home') $p.Substring($HOME.Length).TrimStart('\') }
$rA = T $projA; $rR = T $repoR; $rN = T $repoN
Check 'project file restored' ((Get-Content (Join-Path $rA 'notes.txt')) -eq 'project A notes')
$rClaude = Join-Path $target 'home\.claude\projects'
$rKeyA = Get-ClaudeProjectKey $rA
Check 'projA history restored' (Test-Path (Join-Path $rClaude "$rKeyA\memory\MEMORY.md"))
Check 'subfolder history restored under its own folder name' (@(Get-ChildItem (Join-Path $rClaude "$rKeyA-sub") -Filter *.jsonl -ErrorAction SilentlyContinue).Count -eq 1)
Check 'big file restored byte-for-byte from its parts' ((Get-FileHashHex (Join-Path $rClaude "$rKeyA\big-session.jsonl")) -eq (Get-FileHashHex $big))
Check 'repo with remote: unpushed commits restored (HEAD matches)' ((G $rR rev-parse HEAD) -eq $headR)
Check 'repo with remote: local-only branch restored' ((G $rR rev-parse feature) -eq $featR)
Check 'repo with remote: on the same branch' ((G $rR rev-parse --abbrev-ref HEAD) -eq 'main')
Check 'staged-but-uncommitted change restored' ((Get-Content (Join-Path $rR 'a.txt')) -eq 'v3 staged, not committed')
Check 'untracked file restored' ((Get-Content (Join-Path $rR 'u.txt')) -eq 'untracked')
Check 'repo with no remote: full history restored' ((G $rN rev-parse HEAD) -eq $headN -and @(G $rN log --oneline).Count -eq 2)
Check 'repo with no remote: no leftover temp remote' (-not (G $rN remote))
Check 'repo with no remote: working files match' ((Get-Content (Join-Path $rN 'n.txt')) -eq 'n2')

Write-Host ''
if ($script:fails) { Write-Host "$($script:fails) check(s) FAILED. Sandbox kept at $Sandbox" -ForegroundColor Red; exit 1 }
Write-Host 'All checks passed.' -ForegroundColor Green
if (-not $Keep) { Remove-Item $Sandbox -Recurse -Force }
