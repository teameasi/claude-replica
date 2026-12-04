# Claude Replica

Encrypted, nightly backup of your [Claude Code](https://claude.com/claude-code) working environment to a **private** GitHub repo you own, and a restore that puts it all back on a new PC.

Claude Code keeps a lot on the local disk only: project folders, Claude's memory notes, conversation history and your global Claude settings. If the PC dies, that's gone. Claude Replica backs it up.

- **Encrypted before it leaves the PC.** AES-256 + HMAC-SHA256, built into Windows/.NET, so there's nothing extra to install. Only your recovery key (`CRK-XXXX-...`) can read the backup. Nobody can recover a lost key, including us, GitHub and Anthropic.
- **Opt-in per project.** You tell Claude "add this project to my Claude Replica backup". It shows a preview and enrolls the project only after you say yes.
- **Git-aware.** Git repos inside a project aren't copied; they're re-cloned from GitHub on restore. Only uncommitted and untracked work is copied, and you're warned about commits you haven't pushed.
- **Quiet.** A scheduled task runs at 2 AM and skips the run when nothing changed.
- **Safe across machines.** If another PC wrote the backup since this PC's last run, the nightly job stops instead of overwriting it.

Windows only (Windows PowerShell 5.1, which ships with Windows 10/11).

## Two repos

| | This repo (the tool) | Your vault (made by setup) |
|---|---|---|
| Holds | Scripts, Claude skill, docs | Encrypted backup data only |
| Visibility | Public | **Private**, one per person |
| Changes | Pull requests | Nightly commits by the backup job |

## Install

Easiest: paste the prompt in [TESTING.md](TESTING.md#easiest-let-claude-do-it) into a Claude Code session and let Claude do the setup. Or by hand:

```powershell
winget install --id Git.Git --exact
winget install --id GitHub.cli --exact
```
Close and reopen PowerShell, then:
```powershell
gh auth login
gh repo clone teameasi/claude-replica "$HOME\claude-replica"
& "$HOME\claude-replica\tools\Setup-ClaudeReplica.ps1"
```
Setup creates your private vault repo (`<you>/claude-replica-vault`; use `-Owner <org>` to put it in an organization), installs the Claude skill and registers the nightly task. Then create your recovery key **yourself, in your own window**:
```powershell
& "$HOME\claude-replica\tools\Initialize-ClaudeReplicaKey.ps1"
```
Save the key in a password manager and somewhere off the PC. Then, in any Claude Code session: *"add this project to my Claude Replica backup"*.

## Everyday

| Script (`tools\`) | Purpose |
|---|---|
| `Setup-ClaudeReplica.ps1` | One-time per PC: vault repo, skill, nightly task |
| `Initialize-ClaudeReplicaKey.ps1` | One-time per vault: create and confirm the recovery key (run it yourself) |
| `Add-ClaudeReplicaProject.ps1` | Preview, then enroll with `-Apply` (Claude does this for you) |
| `Remove-ClaudeReplicaProject.ps1` | Stop backing up a project |
| `Sync-ClaudeReplica.ps1` | Back up now |
| `Get-ClaudeReplicaStatus.ps1` | What's enrolled, last backup, task status |
| `Restore-ClaudeReplica.ps1` | Restore everything, one project, or a test copy into a scratch folder |
| `Update-ClaudeReplica.ps1` | Pull the latest tool version (never touches your vault) |
| `Register-ClaudeReplicaTask.ps1` | (Re)create the nightly task |

Restoring: see [RESTORE.md](RESTORE.md). Trying it out for the first time: see [TESTING.md](TESTING.md).

## What's backed up

- Enrolled project folders, except regenerable output (`.git`, `bin`, `obj`, `node_modules`, `.vs`, `packages`, Python caches and venvs, `TestResults`) and files over 95 MB.
- Each enrolled project's Claude history and memory (`~\.claude\projects\<project>\`).
- Global Claude settings: `CLAUDE.md`, `settings.json`, `skills`, `agents`, `commands`, `hooks`, `output-styles`, `plans`, `scheduled-tasks`.

Not backed up: sign-ins and tokens (`~\.claude.json`), caches, Claude worktree folders, and commits you never pushed.

## Contributing

Open a pull request. Test changes with a throwaway vault first: set `$env:CLAUDE_REPLICA_VAULT` and `$env:LOCALAPPDATA` to scratch folders in a fresh PowerShell window so nothing touches your real backup.

## License

[MIT](LICENSE). Use it, change it, share it. No warranty: test your restore before you rely on it.
