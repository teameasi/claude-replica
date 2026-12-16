# One-time setup on a PC. Safe to run again (it only adds what's missing).
#   - creates your PRIVATE vault repo on GitHub (or clones it if you already have one)
#   - installs the claude-replica skill for Claude Code
#   - registers the nightly backup task
# It does NOT create the recovery key; run Initialize-ClaudeReplicaKey.ps1 yourself afterwards (new vault only).
#
#   .\Setup-ClaudeReplica.ps1                                   vault = <your GitHub user>/claude-replica-vault
#   .\Setup-ClaudeReplica.ps1 -Owner my-org                     put the vault repo in an organization instead
#   .\Setup-ClaudeReplica.ps1 -VaultRepo name -VaultPath C:\x   other repo name / local folder
param(
    [string]$Owner,
    [string]$VaultRepo = 'claude-replica-vault',
    [string]$VaultPath = (Join-Path $HOME 'claude-replica-vault'),
    [string]$At = '2:00 AM',
    [switch]$SkipTask
)
$ErrorActionPreference = 'Stop'
function Step([string]$t) { Write-Host "`n== $t" -ForegroundColor Cyan }
function Native { param([scriptblock]$b) $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { & $b 2>&1 } finally { $ErrorActionPreference = $eap } }

Step 'Checking prerequisites'
foreach ($c in 'git', 'gh') { if (-not (Get-Command $c -ErrorAction SilentlyContinue)) { throw "$c is not installed. See README.md (winget install Git.Git / GitHub.cli), then reopen PowerShell." } }
$null = Native { gh auth status }
if ($LASTEXITCODE -ne 0) { throw 'GitHub CLI is not signed in. Run: gh auth login' }
if (-not $Owner) { $Owner = (Native { gh api user --jq .login } | Select-Object -First 1).ToString().Trim() }
$full = "$Owner/$VaultRepo"
Write-Host "Vault repo: $full   local folder: $VaultPath"

# Record where things are, so the tools and Claude can find them.
$stateDir = Join-Path $env:LOCALAPPDATA 'claude-replica'
New-Item -ItemType Directory -Force $stateDir | Out-Null
$toolRoot = Split-Path $PSScriptRoot -Parent
$settingsFile = Join-Path $stateDir 'settings.json'
$settings = [ordered]@{}
if (Test-Path $settingsFile) { (Get-Content $settingsFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $settings[$_.Name] = $_.Value } }   # keep auto-enroll choices
$settings.vaultPath = $VaultPath; $settings.toolPath = $toolRoot; $settings.vaultRepo = $full
[pscustomobject]$settings | ConvertTo-Json | Set-Content $settingsFile -Encoding UTF8

Step 'Vault repo'
$newVault = $false
if (Test-Path (Join-Path $VaultPath '.git')) {
    Write-Host 'Already present locally - leaving it as is.'
} else {
    $null = Native { gh repo view $full --json name }
    if ($LASTEXITCODE -eq 0) {
        Write-Host 'Found it on GitHub - cloning.'
        $out = Native { gh repo clone $full $VaultPath }
        if ($LASTEXITCODE -ne 0) { throw "Clone failed: $out" }
    } else {
        if ((Test-Path $VaultPath) -and @(Get-ChildItem $VaultPath -Force).Count) { throw "$VaultPath exists and is not empty. Pick another -VaultPath." }
        New-Item -ItemType Directory -Force $VaultPath | Out-Null
        @"
# Claude Replica vault

Encrypted backup data made by [claude-replica](https://github.com/teameasi/claude-replica). Keep this repo PRIVATE.
Nothing here is readable without the owner's recovery key. Don't edit by hand; the nightly job commits here.
"@ | Set-Content (Join-Path $VaultPath 'README.md') -Encoding UTF8
        "*.crb binary`n*.json text`n*.md text`n" | Set-Content (Join-Path $VaultPath '.gitattributes') -Encoding ASCII -NoNewline
        $null = Native { git -C $VaultPath init -q -b main }
        $null = Native { git -C $VaultPath add -A }
        $null = Native { git -C $VaultPath commit -q -m 'Create vault' }
        $out = Native { gh repo create $full --private --description 'Encrypted Claude Replica backup (private)' --source $VaultPath --remote origin --push }
        if ($LASTEXITCODE -ne 0) { throw "Could not create $full on GitHub: $out" }
        Write-Host "Created PRIVATE repo $full."
        $newVault = $true
    }
}

Step 'Claude skill'
$skillDst = Join-Path $HOME '.claude\skills\claude-replica'
New-Item -ItemType Directory -Force $skillDst | Out-Null
Copy-Item (Join-Path $toolRoot 'skill\claude-replica\*') $skillDst -Recurse -Force
Write-Host "Installed to $skillDst (new Claude sessions will see it)."

if (-not $SkipTask) {
    Step 'Nightly backup task'
    & (Join-Path $PSScriptRoot 'Register-ClaudeReplicaTask.ps1') -At $At
}

Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force
$cfg = Read-JsonFile (Get-ReplicaPaths).Config
Step 'Next'
if ($cfg -and $cfg.keyCheck) {
    if (Test-Path (Get-ReplicaPaths).Key) {
        Write-Host 'All set on this PC: the recovery key is stored here and backups run nightly.' -ForegroundColor Green
        Write-Host "Check any time with: & `"$PSScriptRoot\Get-ClaudeReplicaStatus.ps1`""
    } else {
        Write-Host 'This vault already has a recovery key. On a new or replacement PC, restore with it:' -ForegroundColor Yellow
        Write-Host "   & `"$PSScriptRoot\Restore-ClaudeReplica.ps1`"    (see RESTORE.md; do NOT run Initialize here)"
    }
} else {
    Write-Host 'Create your recovery key - in this window, yourself (never through Claude):' -ForegroundColor Yellow
    Write-Host "   & `"$PSScriptRoot\Initialize-ClaudeReplicaKey.ps1`""
    Write-Host 'Then, in a Claude Code session, say: "back up all my Claude projects with Claude Replica".'
}
