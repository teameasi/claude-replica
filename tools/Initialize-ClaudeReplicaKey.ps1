# Creates the recovery key for Claude Replica. Run this YOURSELF in your own PowerShell window - never through Claude.
# The key is shown once. It is stored on this PC only in a form locked to your Windows login (DPAPI),
# so nightly backups and restores on THIS PC work without typing it. Any other PC needs you to enter it.
# Encryption is built into Windows/.NET (AES-256 + HMAC-SHA256); nothing extra is installed.
param([switch]$Force)
Import-Module (Join-Path $PSScriptRoot 'ClaudeReplica.psm1') -Force
$P = Get-ReplicaPaths
Assert-Vault

$existing = Read-JsonFile $P.Config
if ($existing -and $existing.keyCheck -and -not $Force) {
    Write-Host 'A recovery key already exists for this backup. Nothing was changed.' -ForegroundColor Yellow
    Write-Host 'Making a new key replaces the whole backup (everything is re-encrypted). Only do that with -Force if you lost the key.'
    exit 1
}

$master = New-MasterKey
$secret = Format-RecoveryKey $master

Clear-Host
Write-Host ''
Write-Host '  ================================  CLAUDE REPLICA RECOVERY KEY  ================================' -ForegroundColor Cyan
Write-Host ''
Write-Host '  This key is the ONLY way to restore your backup.' -ForegroundColor Red
Write-Host '  Anthropic, GitHub and Claude cannot recover it. Nobody can.' -ForegroundColor Red
Write-Host '  If you lose it, your backup is permanently unreadable.' -ForegroundColor Red
Write-Host ''
Write-Host '  Save it in your password manager AND somewhere off this PC (printed, or a second device).' -ForegroundColor Yellow
Write-Host '  This PC dying is the reason the backup exists, so a copy kept only here does not count.' -ForegroundColor Yellow
Write-Host ''
Write-Host "      $secret" -ForegroundColor White -BackgroundColor DarkBlue
Write-Host ''
$copy = Read-Host '  Copy it to the clipboard so you can paste it into your password manager? (y/N)'
$copied = $false
if ($copy -match '^(y|yes)$') { Set-Clipboard -Value $secret; $copied = $true; Write-Host '  Copied. It will be cleared from the clipboard when you finish here.' -ForegroundColor Green }
Write-Host ''

$plainTail = ($secret -replace '-', '')
$tail = $plainTail.Substring($plainTail.Length - 6)
while ($true) {
    $typed = Read-Host '  Type the LAST 6 characters of the key (dashes don''t count) to confirm you saved it, or CANCEL'
    if ($typed -match '^\s*cancel\s*$') {
        if ($copied) { Set-Clipboard -Value ' ' }
        [Array]::Clear($master, 0, $master.Length)
        Clear-Host
        Write-Host 'Cancelled. Nothing was saved and that key was discarded.' -ForegroundColor Yellow
        exit 1
    }
    if (($typed -replace '[\s-]', '').ToUpperInvariant() -eq $tail.ToUpperInvariant()) { break }
    Write-Host '  That does not match. Check what you saved, then try again.' -ForegroundColor Red
}

if ($Force) {
    # New key: old encrypted files can't be read with it, so start the vault over.
    Remove-Item (Join-Path $P.Vault '*') -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $P.Index -Force -ErrorAction SilentlyContinue
}
Save-StoredMasterKey $master
Write-JsonFile $P.Config ([pscustomobject]@{ version = 2; cipher = 'AES-256-CBC + HMAC-SHA256'; keyCheck = (Get-KeyCheck $master); createdUtc = (Get-Date).ToUniversalTime().ToString('o') })
if ($copied) { Set-Clipboard -Value ' ' }
[Array]::Clear($master, 0, $master.Length)
$secret = $null; $plainTail = $null

Clear-Host
Write-Host 'Recovery key confirmed and set up.' -ForegroundColor Green
Write-Host 'The key is no longer on screen. This window can be closed. Tell Claude "key is done".'
