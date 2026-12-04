# Updates the tool itself from GitHub (never touches your vault or key), then refreshes the installed skill.
#   .\Update-ClaudeReplica.ps1
$ErrorActionPreference = 'Stop'
$toolRoot = Split-Path $PSScriptRoot -Parent
$eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
$before = git -C $toolRoot rev-parse --short HEAD 2>$null
$out = git -C $toolRoot pull --ff-only 2>&1; $code = $LASTEXITCODE
$after = git -C $toolRoot rev-parse --short HEAD 2>$null
$ErrorActionPreference = $eap
if ($code -ne 0) { throw "Update failed (local changes in $toolRoot?): $($out -join ' ')" }
$skillDst = Join-Path $HOME '.claude\skills\claude-replica'
New-Item -ItemType Directory -Force $skillDst | Out-Null
Copy-Item (Join-Path $toolRoot 'skill\claude-replica\*') $skillDst -Recurse -Force
if ($before -eq $after) { Write-Output "Already up to date ($after)." }
else {
    Write-Output "Updated $before -> $after. Changes:"
    git -C $toolRoot log --oneline "$before..$after"
}
