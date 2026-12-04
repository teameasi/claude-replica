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

Easiest: open a Claude Code session in a project folder and say:

> Set me up with Claude Replica: https://github.com/teameasi/claude-replica

### For Claude: setting this up for the user

The user asked you to set this up. Do these steps in order, and stop where it says so.

1. Make sure Git and the GitHub CLI are installed (`winget install --id Git.Git --exact`, `winget install --id GitHub.cli --exact`).
2. Run `gh auth status`. If the user isn't signed in, **stop**: ask them to run `gh auth login` in their own PowerShell window and tell you when it's done. Sign-in happens in their browser; don't try to do it for them.
3. Clone this repo to `$HOME\claude-replica` and run `tools\Setup-ClaudeReplica.ps1`. If the user wants the vault in a GitHub organization, add `-Owner <org>`. Tell them what it created, including the private vault repo.
4. If setup says a recovery key is needed, **stop**. Ask the user to run `& "$HOME\claude-replica\tools\Initialize-ClaudeReplicaKey.ps1"` themselves in their own PowerShell window and tell you when they're done. **Never run that script yourself, never ask for or handle the key, and don't read their terminal while it's open.** If setup says the vault already has a key (a new or replacement PC), follow [RESTORE.md](RESTORE.md) instead.
5. To enroll the current project, follow `skill\claude-replica\SKILL.md` (setup installed it, but this session won't load it until a new session starts). Show the preview and **wait for the user's yes** before running with `-Apply`.
6. Run the first backup with `tools\Sync-ClaudeReplica.ps1`, then test-restore with `tools\Restore-ClaudeReplica.ps1 -TargetRoot "$HOME\replica-test"` and tell the user whether their files came back.

### By hand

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
