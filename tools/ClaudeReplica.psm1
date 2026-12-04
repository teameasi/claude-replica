# Claude Replica - encrypted backup of Claude Code projects, memory, history and settings to a private GitHub repo.
# Windows PowerShell 5.1 compatible. Encryption: built-in .NET AES-256-CBC + HMAC-SHA256 (encrypt-then-MAC),
# one encrypted blob per file, keys derived from a 256-bit recovery key (shown to the user once, as CRK-XXXX-...).
#
# Layout of the repo (this folder's parent):
#   config.json            key check value (proves a key is right without revealing it); no secrets
#   vault\catalog.crb      encrypted: manifest, file list, repo list
#   vault\blobs\*.crb      encrypted file contents, opaque names
#   state\last-sync.json   which machine pushed last and when (plain, used by the other-machine safeguard)
# Local state (never committed): %LOCALAPPDATA%\claude-replica

$ErrorActionPreference = 'Stop'

$script:ToolRoot  = Split-Path $PSScriptRoot -Parent
$script:StateDir  = Join-Path $env:LOCALAPPDATA 'claude-replica'
# The vault (your private encrypted backup repo) is separate from the tool. Its location, in order of preference:
# $env:CLAUDE_REPLICA_VAULT, then vaultPath in %LOCALAPPDATA%\claude-replica\settings.json, then ~\claude-replica-vault.
$script:SettingsFile = Join-Path $script:StateDir 'settings.json'
$script:RepoRoot = $env:CLAUDE_REPLICA_VAULT
if (-not $script:RepoRoot -and (Test-Path $script:SettingsFile)) { $script:RepoRoot = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).vaultPath }
if (-not $script:RepoRoot) { $script:RepoRoot = Join-Path $HOME 'claude-replica-vault' }
$script:ClaudeHome = Join-Path $HOME '.claude'
$script:P = @{
    Manifest = Join-Path $script:StateDir 'manifest.json'
    Index    = Join-Path $script:StateDir 'index.json'
    State    = Join-Path $script:StateDir 'state.json'
    Key      = Join-Path $script:StateDir 'recovery-key.dpapi'
    Logs     = Join-Path $script:StateDir 'logs'
    Config   = Join-Path $script:RepoRoot 'config.json'
    Vault    = Join-Path $script:RepoRoot 'vault'
    Blobs    = Join-Path $script:RepoRoot 'vault\blobs'
    Catalog  = Join-Path $script:RepoRoot 'vault\catalog.crb'
    LastSync = Join-Path $script:RepoRoot 'state\last-sync.json'
}
# Folders that can be regenerated (build output, package caches) are never backed up.
$script:DefaultExcludeDirs = @('.git', 'bin', 'obj', 'node_modules', '.vs', 'packages', '__pycache__', '.venv', 'venv',
                               '.pytest_cache', '.mypy_cache', 'TestResults')
# Top-level items of ~\.claude that are worth restoring. Caches, telemetry, sessions and server-managed policy files are not.
$script:GlobalItems = @('CLAUDE.md', 'settings.json', 'skills', 'agents', 'commands', 'hooks', 'output-styles', 'plans', 'scheduled-tasks')
$script:MaxFileBytes = 95MB   # GitHub rejects files over 100 MB
$script:SecretLike = '(?i)(^\.env|\.pfx$|\.p12$|\.pem$|\.key$|secret|credential|id_rsa|id_ed25519)'

# ---------- small helpers ----------

function Get-ReplicaPaths { $script:P }
function Get-VaultRoot { $script:RepoRoot }
function Get-ToolRoot { $script:ToolRoot }
function Assert-Vault {
    if (-not (Test-Path (Join-Path $script:RepoRoot '.git'))) {
        throw "No backup vault found at $($script:RepoRoot). Run tools\Setup-ClaudeReplica.ps1 first (or clone your vault repo there for a restore)."
    }
}

# ---------- encryption: built-in .NET only ----------
# Blob format: "CRB1" | IV (16) | AES-256-CBC ciphertext | HMAC-SHA256 (32) over everything before it.

$script:B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
$script:Magic = [byte[]](0x43, 0x52, 0x42, 0x31)

function ConvertTo-Base32([byte[]]$Bytes) {
    $sb = New-Object Text.StringBuilder; $buffer = 0; $bits = 0
    foreach ($b in $Bytes) {
        $buffer = ($buffer -shl 8) -bor $b; $bits += 8
        while ($bits -ge 5) { $bits -= 5; [void]$sb.Append($script:B32[($buffer -shr $bits) -band 31]) }
        $buffer = $buffer -band ((1 -shl $bits) - 1)
    }
    if ($bits -gt 0) { [void]$sb.Append($script:B32[($buffer -shl (5 - $bits)) -band 31]) }
    $sb.ToString()
}

function ConvertFrom-Base32([string]$Text) {
    $out = New-Object System.Collections.Generic.List[byte]; $buffer = 0; $bits = 0
    foreach ($ch in $Text.ToCharArray()) {
        $v = $script:B32.IndexOf($ch)
        if ($v -lt 0) { throw "The recovery key contains '$ch', which is not part of a key. Check for typos." }
        $buffer = ($buffer -shl 5) -bor $v; $bits += 5
        if ($bits -ge 8) { $bits -= 8; $out.Add([byte](($buffer -shr $bits) -band 255)); $buffer = $buffer -band ((1 -shl $bits) - 1) }
    }
    , $out.ToArray()
}

function New-MasterKey { $k = New-Object byte[] 32; $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $rng.GetBytes($k); $rng.Dispose(); , $k }

function Format-RecoveryKey([byte[]]$Key) {
    $s = ConvertTo-Base32 $Key
    'CRK-' + ((($s -split '(.{4})') | Where-Object { $_ }) -join '-')
}

function ConvertFrom-RecoveryKey([string]$Text) {
    $t = ($Text.ToUpperInvariant() -replace '^\s*CRK-', '') -replace '[\s-]', ''
    $t = $t.Replace('0', 'O').Replace('1', 'I').Replace('8', 'B')   # forgive look-alike characters
    $k = ConvertFrom-Base32 $t
    if ($k.Length -ne 32) { throw 'That recovery key is the wrong length. Check for missing or extra characters.' }
    , $k
}

function Get-HmacBytes([byte[]]$Key, [byte[]]$Data) {
    $h = [Security.Cryptography.HMACSHA256]::new($Key)
    try { , $h.ComputeHash($Data) } finally { $h.Dispose() }
}
function Get-SubKey([byte[]]$Master, [string]$Purpose) { , (Get-HmacBytes $Master ([Text.Encoding]::UTF8.GetBytes("claude-replica $Purpose v1"))) }
function Get-KeyCheck([byte[]]$Master) { ((Get-SubKey $Master 'check')[0..15] | ForEach-Object { $_.ToString('x2') }) -join '' }

function Protect-Bytes([byte[]]$Plain, [byte[]]$Master) {
    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.KeySize = 256; $aes.Mode = [Security.Cryptography.CipherMode]::CBC; $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
        $aes.Key = Get-SubKey $Master 'enc'; $aes.GenerateIV(); $iv = $aes.IV
        $enc = $aes.CreateEncryptor(); $ct = $enc.TransformFinalBlock($Plain, 0, $Plain.Length); $enc.Dispose()
    } finally { $aes.Dispose() }
    $ms = New-Object IO.MemoryStream
    $ms.Write($script:Magic, 0, 4); $ms.Write($iv, 0, 16); $ms.Write($ct, 0, $ct.Length)
    $mac = Get-HmacBytes (Get-SubKey $Master 'mac') $ms.ToArray()
    $ms.Write($mac, 0, 32)
    , $ms.ToArray()
}

function Unprotect-Bytes([byte[]]$Data, [byte[]]$Master) {
    if ($Data.Length -lt 68 -or $Data[0] -ne 0x43 -or $Data[1] -ne 0x52 -or $Data[2] -ne 0x42 -or $Data[3] -ne 0x31) { throw 'Not a Claude Replica encrypted file.' }
    $bodyLen = $Data.Length - 32
    $body = New-Object byte[] $bodyLen; [Array]::Copy($Data, 0, $body, 0, $bodyLen)
    $mac = Get-HmacBytes (Get-SubKey $Master 'mac') $body
    $diff = 0; for ($i = 0; $i -lt 32; $i++) { $diff = $diff -bor ($mac[$i] -bxor $Data[$bodyLen + $i]) }
    if ($diff -ne 0) { throw 'Decryption failed: wrong recovery key, or the backup file is damaged.' }
    $iv = New-Object byte[] 16; [Array]::Copy($body, 4, $iv, 0, 16)
    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.KeySize = 256; $aes.Mode = [Security.Cryptography.CipherMode]::CBC; $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
        $aes.Key = Get-SubKey $Master 'enc'; $aes.IV = $iv
        $dec = $aes.CreateDecryptor(); $plain = $dec.TransformFinalBlock($body, 20, $bodyLen - 20); $dec.Dispose()
    } finally { $aes.Dispose() }
    , $plain
}

# Reads a file even while another program (e.g. Claude writing a conversation log) has it open.
function Read-BytesShared([string]$Path) {
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    try { $ms = New-Object IO.MemoryStream; $fs.CopyTo($ms); , $ms.ToArray() } finally { $fs.Dispose() }
}

function Get-Sha256Hex([byte[]]$Bytes) { $s = [Security.Cryptography.SHA256]::Create(); try { (($s.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $s.Dispose() } }

function Save-StoredMasterKey([byte[]]$Master) {
    New-Item -ItemType Directory -Force $script:StateDir | Out-Null
    ConvertTo-SecureString -String (Format-RecoveryKey $Master) -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -Path $script:P.Key -Encoding ASCII
}

function ConvertFrom-SecureText([Security.SecureString]$Secure) {
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# The key is stored on this PC only in a form locked to the Windows login (DPAPI). Other PCs must type it.
function Get-MasterKey([switch]$AllowPrompt) {
    $cfg = Read-Config
    $k = $null
    if (Test-Path $script:P.Key) { $k = ConvertFrom-RecoveryKey (ConvertFrom-SecureText (Get-Content $script:P.Key | ConvertTo-SecureString)) }
    elseif ($AllowPrompt) { $k = ConvertFrom-RecoveryKey (ConvertFrom-SecureText (Read-Host 'Enter your Claude Replica recovery key (CRK-...)' -AsSecureString)) }
    else { throw "This PC doesn't have the recovery key stored, so it can't make backups. Run Restore-ClaudeReplica.ps1 (it asks for the key and stores it), or Initialize-ClaudeReplicaKey.ps1 for a brand-new backup." }
    if ((Get-KeyCheck $k) -ne $cfg.keyCheck) { throw 'That recovery key does not match this backup.' }
    , $k
}

function Invoke-Git {
    param([string]$Dir, [string[]]$GitArgs, [switch]$AllowFail)
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $enc = [Console]::OutputEncoding; [Console]::OutputEncoding = [Text.Encoding]::UTF8
    try { $out = & git -C $Dir -c core.quotepath=off @GitArgs 2>$null; $code = $LASTEXITCODE }
    finally { [Console]::OutputEncoding = $enc; $ErrorActionPreference = $eap }
    if ($code -ne 0) {
        if ($AllowFail) { return @() }
        throw "git $($GitArgs -join ' ') failed in $Dir (exit $code)"
    }
    @($out | ForEach-Object { "$_" })
}

function ConvertTo-PortablePath([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    if ($full.StartsWith($HOME, [StringComparison]::OrdinalIgnoreCase)) { return '~' + $full.Substring($HOME.Length) }
    $full
}

function ConvertFrom-PortablePath([string]$Path) {
    if ($Path.StartsWith('~')) { return $HOME + $Path.Substring(1) }
    $Path
}

# Claude Code names each project's history folder after the full path with every non-alphanumeric character turned into '-'.
function Get-ClaudeProjectKey([string]$FullPath) { $FullPath.TrimEnd('\') -replace '[^A-Za-z0-9]', '-' }

function Get-Slug([string]$s) { (($s.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')) }

function Get-StringHash([string]$s) {
    $sha = [Security.Cryptography.SHA256]::Create()
    (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($s.ToLowerInvariant())) | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 40)
}

function Read-JsonFile([string]$Path) { if (Test-Path $Path) { Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json } }
function Write-JsonFile([string]$Path, $Object) {
    New-Item -ItemType Directory -Force (Split-Path $Path -Parent) | Out-Null
    $Object | ConvertTo-Json -Depth 12 | Set-Content -Path $Path -Encoding UTF8
}

function Read-Config {
    $c = Read-JsonFile $script:P.Config
    if (-not $c -or -not $c.keyCheck) { throw 'No recovery key has been set up yet. Run tools\Initialize-ClaudeReplicaKey.ps1 yourself, in your own PowerShell window.' }
    $c
}

function Read-Manifest {
    $m = Read-JsonFile $script:P.Manifest
    if (-not $m) { $m = [pscustomobject]@{ version = 1; projects = @() } }
    $m.projects = @($m.projects | Where-Object { $_ })
    $m
}
function Save-Manifest($m) { Write-JsonFile $script:P.Manifest $m }

function Read-State {
    $h = @{ lastPushedCommit = $null; lastSyncId = $null; reposJson = $null; manifestJson = $null; lastSyncUtc = $null }
    $s = Read-JsonFile $script:P.State
    if ($s) { foreach ($pr in $s.PSObject.Properties) { $h[$pr.Name] = $pr.Value } }
    $h
}
function Save-State($h) { Write-JsonFile $script:P.State $h }

function Read-Index {
    $h = @{}
    $j = Read-JsonFile $script:P.Index
    if ($j) { foreach ($pr in $j.PSObject.Properties) { $h[$pr.Name] = @{ id = $pr.Value.id; sha = $pr.Value.sha; size = [int64]$pr.Value.size; mtime = [int64]$pr.Value.mtime } } }
    $h
}
function Save-Index($h) { Write-JsonFile $script:P.Index $h }

# ---------- scanning ----------

function Test-SkippedDir([IO.DirectoryInfo]$d, [string[]]$ExcludeNames) {
    if ($ExcludeNames -contains $d.Name) { return $true }
    if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $true }
    if ($d.FullName -match '\\\.claude\\worktrees$') { return $true }   # Claude-managed worktrees; reported, not copied
    $false
}

function Get-TreeFiles([string]$Root, [string[]]$ExcludeNames) {
    $files = New-Object System.Collections.Generic.List[System.IO.FileInfo]
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($Root)
    while ($stack.Count -gt 0) {
        $di = New-Object IO.DirectoryInfo ($stack.Pop())
        try {
            foreach ($f in $di.GetFiles()) { $files.Add($f) }
            foreach ($c in $di.GetDirectories()) { if (-not (Test-SkippedDir $c $ExcludeNames)) { $stack.Push($c.FullName) } }
        } catch { Write-Warning "Cannot read $($di.FullName): $($_.Exception.Message)" }
    }
    , $files
}

function Find-Repos([string]$Root, [string[]]$ExcludeNames) {
    $repos = @()
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($Root)
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        if (Test-Path -LiteralPath (Join-Path $d '.git')) { $repos += $d }
        try { foreach ($c in (New-Object IO.DirectoryInfo $d).GetDirectories()) { if (-not (Test-SkippedDir $c $ExcludeNames)) { $stack.Push($c.FullName) } } } catch { }
    }
    $repos
}

function Get-RepoInfo([string]$RepoDir) {
    $remote = @(Invoke-Git $RepoDir @('remote', 'get-url', 'origin') -AllowFail) | Select-Object -First 1
    $branch = @(Invoke-Git $RepoDir @('rev-parse', '--abbrev-ref', 'HEAD') -AllowFail) | Select-Object -First 1
    $head   = @(Invoke-Git $RepoDir @('rev-parse', 'HEAD') -AllowFail) | Select-Object -First 1
    $ahead  = @(Invoke-Git $RepoDir @('rev-list', '--count', '@{u}..HEAD') -AllowFail) | Select-Object -First 1
    $tracked  = Invoke-Git $RepoDir @('ls-files') -AllowFail
    $modified = Invoke-Git $RepoDir @('ls-files', '-m') -AllowFail
    $restorable = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $mod = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($m in $modified) { [void]$mod.Add($m) }
    foreach ($t in $tracked) { if (-not $mod.Contains($t)) { [void]$restorable.Add((Join-Path $RepoDir ($t -replace '/', '\'))) } }
    [pscustomobject]@{
        Dir = $RepoDir; Remote = $remote; Branch = $branch; Head = $head
        Unpushed = $(if ($null -ne $ahead -and "$ahead" -ne '') { [int]$ahead } else { -1 })   # -1 = no upstream branch
        Restorable = $restorable
    }
}

# Everything one project contributes to the backup: files, Claude history/memory folders, and nested git repos.
function Get-ProjectScan($Project) {
    $root = ConvertFrom-PortablePath $Project.path
    $exclude = @($script:DefaultExcludeDirs) + @($Project.excludeDirs | Where-Object { $_ })
    $entries = New-Object System.Collections.Generic.List[object]
    $warnings = New-Object System.Collections.Generic.List[string]
    $repos = @()
    $skipped = @()   # files over the size limit
    $secretLike = @()

    $skipSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($rd in (Find-Repos $root $exclude)) {
        $ri = Get-RepoInfo $rd
        foreach ($x in $ri.Restorable) { [void]$skipSet.Add($x) }
        $rel = $rd.Substring($root.Length).TrimStart('\') -replace '\\', '/'
        $repos += [pscustomobject]@{ project = $Project.id; rel = $rel; remote = $ri.Remote; branch = $ri.Branch; head = $ri.Head; unpushed = $ri.Unpushed }
        $label = $(if ($rel) { $rel } else { '(project root)' })
        if (-not $ri.Remote) { $warnings.Add("Repo '$label' in $($Project.name) has NO GitHub remote - only its uncommitted/untracked files are backed up, not its history.") }
        elseif ($ri.Unpushed -gt 0) { $warnings.Add("Repo '$label' in $($Project.name) has $($ri.Unpushed) commit(s) not pushed to GitHub - push them or they are not protected.") }
        elseif ($ri.Unpushed -lt 0) { $warnings.Add("Repo '$label' in $($Project.name) branch '$($ri.Branch)' has no upstream on GitHub - its commits are not protected.") }
    }

    foreach ($f in (Get-TreeFiles $root $exclude)) {
        if ($skipSet.Contains($f.FullName)) { continue }   # tracked and unchanged: restored by cloning the repo
        if ($f.Length -gt $script:MaxFileBytes) { $skipped += $f.FullName; continue }
        if ($f.Name -match $script:SecretLike) { $secretLike += $f.FullName }
        $rel = $f.FullName.Substring($root.Length).TrimStart('\') -replace '\\', '/'
        $entries.Add([pscustomobject]@{ Logical = "p/$($Project.id)/f/$rel"; Source = $f.FullName; Size = $f.Length; Mtime = $f.LastWriteTimeUtc.Ticks })
    }

    $worktrees = @()
    $wt = Join-Path $root '.claude\worktrees'
    if (Test-Path $wt) { $worktrees = @(Get-ChildItem $wt -Directory | ForEach-Object { $_.Name }) }
    if ($worktrees.Count) { $warnings.Add("$($Project.name) has Claude worktrees ($($worktrees -join ', ')). Worktree folders are not copied - push their branches to keep that work.") }

    $key = Get-ClaudeProjectKey $root
    $claudeDirs = @()
    $projBase = Join-Path $script:ClaudeHome 'projects'
    if (Test-Path $projBase) {
        $claudeDirs = @(Get-ChildItem $projBase -Directory | Where-Object { $_.Name -eq $key -or $_.Name -like "$key--claude-worktrees-*" })
    }
    foreach ($cd in $claudeDirs) {
        $tag = $cd.Name.Substring($key.Length); if (-not $tag) { $tag = '_' }
        foreach ($f in (Get-TreeFiles $cd.FullName @())) {
            if ($f.Length -gt $script:MaxFileBytes) { $skipped += $f.FullName; continue }
            $rel = $f.FullName.Substring($cd.FullName.Length).TrimStart('\') -replace '\\', '/'
            $entries.Add([pscustomobject]@{ Logical = "p/$($Project.id)/c/$tag/$rel"; Source = $f.FullName; Size = $f.Length; Mtime = $f.LastWriteTimeUtc.Ticks })
        }
    }
    foreach ($s in $skipped) { $warnings.Add("Skipped (over 95 MB): $s") }

    [pscustomobject]@{ Root = $root; Entries = $entries; Repos = $repos; Warnings = $warnings; SecretLike = $secretLike
                       ClaudeDirs = $claudeDirs; Worktrees = $worktrees; TooLarge = $skipped }
}

function Get-GlobalEntries {
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($item in $script:GlobalItems) {
        $p = Join-Path $script:ClaudeHome $item
        if (Test-Path $p -PathType Leaf) {
            $f = Get-Item $p
            $entries.Add([pscustomobject]@{ Logical = "g/$item"; Source = $f.FullName; Size = $f.Length; Mtime = $f.LastWriteTimeUtc.Ticks })
        } elseif (Test-Path $p -PathType Container) {
            foreach ($f in (Get-TreeFiles $p @())) {
                $rel = $f.FullName.Substring($script:ClaudeHome.Length).TrimStart('\') -replace '\\', '/'
                $entries.Add([pscustomobject]@{ Logical = "g/$rel"; Source = $f.FullName; Size = $f.Length; Mtime = $f.LastWriteTimeUtc.Ticks })
            }
        }
    }
    , $entries
}

# ---------- enrollment ----------

function Get-EnrollmentReport([string]$Path, [string]$Name, [string[]]$ExcludeDirs) {
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { throw "Folder not found: $full" }
    if (-not $Name) { $Name = Split-Path $full -Leaf }
    $m = Read-Manifest
    $conflicts = @()
    foreach ($p in $m.projects) {
        $pf = ConvertFrom-PortablePath $p.path
        if ($pf -eq $full) { $conflicts += "Already enrolled as '$($p.name)'." }
        elseif ($full.StartsWith($pf + '\', [StringComparison]::OrdinalIgnoreCase)) { $conflicts += "This folder is inside enrolled project '$($p.name)' ($pf), so it is already backed up." }
        elseif ($pf.StartsWith($full + '\', [StringComparison]::OrdinalIgnoreCase)) { $conflicts += "This folder contains enrolled project '$($p.name)' ($pf). Remove that one first, or enroll a different folder." }
    }
    $id = Get-Slug $Name; $n = 2
    while (@($m.projects | Where-Object { $_.id -eq $id }).Count) { $id = "$(Get-Slug $Name)-$n"; $n++ }
    $project = [pscustomobject]@{ id = $id; name = $Name; path = (ConvertTo-PortablePath $full); excludeDirs = @($ExcludeDirs | Where-Object { $_ }); enrolledUtc = (Get-Date).ToUniversalTime().ToString('o') }

    $scan = Get-ProjectScan $project
    $projFiles = @($scan.Entries | Where-Object { $_.Logical -like "p/$id/f/*" })
    $histFiles = @($scan.Entries | Where-Object { $_.Logical -like "p/$id/c/*" })
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("PROJECT:   $Name  (id: $id)")
    $lines.Add("FOLDER:    $full")
    $lines.Add("EXCLUDED:  $((@($script:DefaultExcludeDirs) + @($project.excludeDirs)) -join ', ')")
    $lines.Add('')
    $lines.Add("FILES TO BACK UP: $($projFiles.Count) files, $([math]::Round((($projFiles | Measure-Object Size -Sum).Sum) / 1MB, 2)) MB")
    foreach ($f in ($projFiles | Sort-Object Size -Descending | Select-Object -First 5)) { $lines.Add(("   {0,10:N0} KB  {1}" -f ($f.Size / 1KB), ($f.Logical -replace "^p/$id/f/", ''))) }
    $lines.Add('')
    $lines.Add("GIT REPOS FOUND: $(@($scan.Repos).Count)")
    foreach ($r in $scan.Repos) {
        $state = $(if (-not $r.remote) { 'NO REMOTE' } elseif ($r.unpushed -gt 0) { "$($r.unpushed) unpushed commit(s)" } elseif ($r.unpushed -lt 0) { 'branch has no upstream' } else { 'pushed' })
        $lines.Add("   $(if ($r.rel) { $r.rel } else { '(project root)' })  ->  $(if ($r.remote) { $r.remote } else { '-' })  [$($r.branch)]  $state")
    }
    if (@($scan.Repos).Count) { $lines.Add('   Repos are restored by cloning; only their uncommitted, untracked and git-ignored files are copied.') }
    $lines.Add('')
    $lines.Add("CLAUDE HISTORY AND MEMORY: $(@($scan.ClaudeDirs).Count) folder(s), $($histFiles.Count) files, $(@($histFiles | Where-Object { $_.Logical -like '*.jsonl' }).Count) conversation file(s), $(@($histFiles | Where-Object { $_.Logical -like '*/memory/*' }).Count) memory file(s)")
    if ($scan.SecretLike.Count) {
        $lines.Add('')
        $lines.Add("POSSIBLE SECRETS ($($scan.SecretLike.Count)) - these WILL be backed up (encrypted). Confirm that is OK:")
        foreach ($s in $scan.SecretLike) { $lines.Add("   $s") }
    }
    if ($scan.Warnings.Count) { $lines.Add(''); $lines.Add('WARNINGS:'); foreach ($w in $scan.Warnings) { $lines.Add("   - $w") } }
    if ($conflicts.Count) { $lines.Add(''); $lines.Add('CANNOT ENROLL:'); foreach ($c in $conflicts) { $lines.Add("   - $c") } }

    [pscustomobject]@{ Ok = ($conflicts.Count -eq 0); Project = $project; Report = ($lines -join [Environment]::NewLine) }
}

function Add-ReplicaProject($Project) {
    $m = Read-Manifest
    $m.projects = @($m.projects) + @($Project)
    Save-Manifest $m
}

function Remove-ReplicaProject([string]$NameOrId) {
    $m = Read-Manifest
    $keep = @($m.projects | Where-Object { $_.name -ne $NameOrId -and $_.id -ne $NameOrId })
    if ($keep.Count -eq @($m.projects).Count) { throw "No enrolled project named '$NameOrId'." }
    $m.projects = $keep
    Save-Manifest $m
}

# ---------- sync ----------

function Invoke-ReplicaSync {
    param([switch]$Force)
    Assert-Vault
    $m = Read-Manifest
    $state = Read-State
    $machine = $env:COMPUTERNAME

    # Safeguard: never overwrite a backup that another machine pushed after this machine's last push.
    # Every backup writes a new syncId into state\last-sync.json; ordinary commits (docs, manual edits) don't touch it.
    $hasRemote = @(Invoke-Git $script:RepoRoot @('remote') -AllowFail) -contains 'origin'
    if ($hasRemote) {
        Invoke-Git $script:RepoRoot @('fetch', 'origin', '--quiet') -AllowFail | Out-Null
        $remoteHead = @(Invoke-Git $script:RepoRoot @('rev-parse', 'origin/main') -AllowFail) | Select-Object -First 1
        $who = $null
        if ($remoteHead) { $who = (@(Invoke-Git $script:RepoRoot @('show', 'origin/main:state/last-sync.json') -AllowFail) -join '') | ConvertFrom-Json -ErrorAction SilentlyContinue }
        $foreign = $false
        if ($who -and $who.syncId) { $foreign = ($who.syncId -ne $state.lastSyncId) }
        elseif ($who) { $foreign = ($who.machine -ne $machine) }   # backups made before syncIds existed
        if ($foreign -and -not $Force) {
            throw "STOPPED: the backup on GitHub was last written by $($who.machine) at $($who.timeUtc) UTC, not by this PC's last backup. Syncing now could overwrite that work, so nothing was changed. Switching machines is a phase II feature - ask Claude before forcing anything."
        }
        $localHead = @(Invoke-Git $script:RepoRoot @('rev-parse', 'HEAD') -AllowFail) | Select-Object -First 1
        if ($remoteHead -and $localHead -ne $remoteHead) { Invoke-Git $script:RepoRoot @('merge', '--ff-only', 'origin/main') -AllowFail | Out-Null }
    }

    if (-not @($m.projects).Count) { Write-Output 'No projects enrolled yet - nothing to back up.'; return }
    $master = Get-MasterKey

    $desired = [ordered]@{}
    $warnings = New-Object System.Collections.Generic.List[string]
    $allRepos = @()
    $missingProjects = @()
    foreach ($proj in $m.projects) {
        $root = ConvertFrom-PortablePath $proj.path
        if (-not (Test-Path -LiteralPath $root)) { $missingProjects += $proj.id; $warnings.Add("Project '$($proj.name)' folder not found ($root) - kept its previous backup unchanged."); continue }
        $scan = Get-ProjectScan $proj
        foreach ($e in $scan.Entries) { $desired[$e.Logical] = $e }
        $allRepos += $scan.Repos
        foreach ($w in $scan.Warnings) { $warnings.Add($w) }
    }
    foreach ($e in (Get-GlobalEntries)) { $desired[$e.Logical] = $e }

    $index = Read-Index
    New-Item -ItemType Directory -Force $script:P.Blobs | Out-Null
    $added = 0; $changed = 0; $removed = 0
    foreach ($e in $desired.Values) {
        $id = Get-StringHash $e.Logical
        $blob = Join-Path $script:P.Blobs "$id.crb"
        $prev = $index[$e.Logical]
        if ($prev -and $prev.size -eq $e.Size -and $prev.mtime -eq $e.Mtime -and (Test-Path $blob)) { continue }
        try { $bytes = Read-BytesShared $e.Source } catch { $warnings.Add("Could not read $($e.Source): $($_.Exception.Message)"); continue }
        $sha = Get-Sha256Hex $bytes
        if ($prev -and $prev.sha -eq $sha -and (Test-Path $blob)) { $prev.size = $e.Size; $prev.mtime = $e.Mtime; continue }
        try { [IO.File]::WriteAllBytes($blob, (Protect-Bytes $bytes $master)) } catch { $warnings.Add("Encryption failed for $($e.Source): $($_.Exception.Message)"); continue }
        if ($prev) { $changed++ } else { $added++ }
        $index[$e.Logical] = @{ id = $id; sha = $sha; size = $e.Size; mtime = $e.Mtime }
    }
    foreach ($k in @($index.Keys)) {
        if ($desired.Contains($k)) { continue }
        if ($missingProjects | Where-Object { $k -like "p/$_/*" }) { continue }
        $blob = Join-Path $script:P.Blobs "$($index[$k].id).crb"
        if (Test-Path $blob) { Remove-Item $blob -Force }
        $index.Remove($k); $removed++
    }

    $reposJson = ConvertTo-Json @($allRepos) -Depth 5 -Compress
    $manifestJson = ConvertTo-Json $m -Depth 10 -Compress
    $metaChanged = ($state.reposJson -ne $reposJson) -or ($state.manifestJson -ne $manifestJson) -or -not (Test-Path $script:P.Catalog)
    if (($added + $changed + $removed) -eq 0 -and -not $metaChanged -and -not $Force) {
        Save-Index $index
        Write-Output "No activity since the last backup - nothing to upload. ($($desired.Count) files checked)"
        foreach ($w in $warnings) { Write-Output "WARNING: $w" }
        return
    }

    # Catalog: everything a restore needs, encrypted.
    $files = foreach ($k in $index.Keys) { [pscustomobject]@{ logical = $k; id = $index[$k].id; sha = $index[$k].sha; size = $index[$k].size } }
    $catalog = [pscustomobject]@{ version = 1; machine = $machine; createdUtc = (Get-Date).ToUniversalTime().ToString('o'); homeAtBackup = $HOME
                                  manifest = $m; repos = @($allRepos); files = @($files) }
    $catalogJson = $catalog | ConvertTo-Json -Depth 12
    [IO.File]::WriteAllBytes($script:P.Catalog, (Protect-Bytes ([Text.Encoding]::UTF8.GetBytes($catalogJson)) $master))
    $syncId = [guid]::NewGuid().ToString()
    Write-JsonFile $script:P.LastSync ([pscustomobject]@{ syncId = $syncId; machine = $machine; timeUtc = (Get-Date).ToUniversalTime().ToString('s'); files = $index.Count; added = $added; changed = $changed; removed = $removed })

    Invoke-Git $script:RepoRoot @('add', '-A') | Out-Null
    Invoke-Git $script:RepoRoot @('commit', '-q', '-m', "Backup from $machine $(Get-Date -Format 'yyyy-MM-dd HH:mm') (+$added ~$changed -$removed)") -AllowFail | Out-Null
    Save-Index $index
    if ($hasRemote) {
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        $pushOut = & git -C $script:RepoRoot push origin HEAD:main 2>&1; $pushCode = $LASTEXITCODE
        $ErrorActionPreference = $eap
        if ($pushCode -ne 0) { throw "Backup was saved locally but the push to GitHub failed: $($pushOut -join ' ')" }
        $state.lastPushedCommit = @(Invoke-Git $script:RepoRoot @('rev-parse', 'HEAD')) | Select-Object -First 1
    }
    $state.lastSyncId = $syncId
    $state.reposJson = $reposJson; $state.manifestJson = $manifestJson; $state.lastSyncUtc = (Get-Date).ToUniversalTime().ToString('o')
    Save-State $state
    Write-Output "Backup complete: $added added, $changed changed, $removed removed, $($index.Count) files total$(if (-not $hasRemote) { ' (no GitHub remote yet - saved locally only)' })."
    foreach ($w in $warnings) { Write-Output "WARNING: $w" }
}

# ---------- restore ----------

function Get-LongPath([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.StartsWith('\\?\')) { return $full }
    if ($full.StartsWith('\\')) { return '\\?\UNC\' + $full.Substring(2) }
    '\\?\' + $full
}

function Invoke-ReplicaRestore {
    param([string]$TargetRoot, [string[]]$Project, [switch]$Force)
    if (-not (Test-Path $script:P.Catalog)) { throw "No backup found at $($script:P.Catalog). Clone your vault repo there first (see RESTORE.md)." }
    $master = Get-MasterKey -AllowPrompt
    try {
        $catalog = [Text.Encoding]::UTF8.GetString((Unprotect-Bytes ([IO.File]::ReadAllBytes($script:P.Catalog)) $master)) | ConvertFrom-Json

        function Resolve-Target([string]$Portable) {
            if (-not $TargetRoot) { return ConvertFrom-PortablePath $Portable }
            if ($Portable.StartsWith('~')) { return Join-Path (Join-Path $TargetRoot 'home') $Portable.Substring(1).TrimStart('\') }
            Join-Path $TargetRoot ($Portable -replace ':', '')
        }
        $claudeHomeT = Resolve-Target '~\.claude'
        $projects = @{}
        foreach ($p in @($catalog.manifest.projects)) {
            if ($Project -and -not ($Project -contains $p.name -or $Project -contains $p.id)) { continue }
            $projects[$p.id] = @{ Def = $p; Root = (Resolve-Target $p.path) }
        }

        $cloned = 0; $written = 0; $existing = 0; $failed = 0
        foreach ($r in (@($catalog.repos) | Where-Object { $projects.ContainsKey($_.project) } | Sort-Object { $_.rel.Length })) {
            $dir = $projects[$r.project].Root
            if ($r.rel) { $dir = Join-Path $dir ($r.rel -replace '/', '\') }
            if (-not $r.remote) { Write-Output "NOTE: $dir had no GitHub remote - only its uncommitted files can be restored."; continue }
            if ((Test-Path $dir) -and @(Get-ChildItem $dir -Force).Count) { Write-Output "SKIP clone (folder not empty): $dir"; continue }
            New-Item -ItemType Directory -Force (Split-Path $dir -Parent) | Out-Null
            $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            & git clone --quiet --branch $r.branch $r.remote $dir 2>&1 | Out-Null; $code = $LASTEXITCODE
            $ErrorActionPreference = $eap
            if ($code -ne 0) { Write-Output "FAILED to clone $($r.remote) into $dir"; $failed++ } else { $cloned++ }
        }

        $restoredIndex = @{}
        foreach ($f in @($catalog.files)) {
            $target = $null
            if ($f.logical -match '^g/(.+)$') { if ($Project) { continue }; $target = Join-Path $claudeHomeT ($Matches[1] -replace '/', '\') }
            elseif ($f.logical -match '^p/([^/]+)/f/(.+)$') { if (-not $projects.ContainsKey($Matches[1])) { continue }; $target = Join-Path $projects[$Matches[1]].Root ($Matches[2] -replace '/', '\') }
            elseif ($f.logical -match '^p/([^/]+)/c/([^/]+)/(.+)$') {
                if (-not $projects.ContainsKey($Matches[1])) { continue }
                $tag = $(if ($Matches[2] -eq '_') { '' } else { $Matches[2] })
                $key = (Get-ClaudeProjectKey $projects[$Matches[1]].Root) + $tag
                $target = Join-Path (Join-Path (Join-Path $claudeHomeT 'projects') $key) ($Matches[3] -replace '/', '\')
            } else { continue }
            $lp = Get-LongPath $target   # allows paths past Windows' 260-character limit
            if ([IO.File]::Exists($lp) -and -not $Force) { $existing++; continue }
            try {
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($lp))
                [IO.File]::WriteAllBytes($lp, (Unprotect-Bytes ([IO.File]::ReadAllBytes((Join-Path $script:P.Blobs "$($f.id).crb"))) $master))
            } catch { Write-Output "FAILED: $target ($($_.Exception.Message))"; $failed++; continue }
            $written++
            $fi = New-Object IO.FileInfo $lp
            $restoredIndex[$f.logical] = @{ id = $f.id; sha = $f.sha; size = $fi.Length; mtime = $fi.LastWriteTimeUtc.Ticks }
        }

        if (-not $TargetRoot -and -not $Project) {
            # This machine now holds the backup: adopt its manifest and become the machine allowed to push.
            Save-Manifest $catalog.manifest
            Save-Index $restoredIndex
            Save-StoredMasterKey $master   # so nightly backups on this PC work without typing the key
            $st = Read-State
            $st.lastPushedCommit = @(Invoke-Git $script:RepoRoot @('rev-parse', 'HEAD')) | Select-Object -First 1
            $ls = Read-JsonFile $script:P.LastSync
            $st.lastSyncId = $(if ($ls) { $ls.syncId } else { $null })
            Save-State $st
        }
        Write-Output "Restore finished: $written files written, $cloned repos cloned, $existing existing files left alone$(if ($existing) { ' (use -Force to overwrite)' }), $failed failures."
        Write-Output "Backup was made on $($catalog.machine) at $($catalog.createdUtc) UTC."
    } finally {
        [Array]::Clear($master, 0, $master.Length)
    }
}

Export-ModuleMember -Function *
