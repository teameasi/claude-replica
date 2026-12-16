# Claude Replica

Encrypted, nightly backup of your [Claude Code](https://claude.com/claude-code) working environment to a **private** GitHub repo you own, and a restore that puts it all back on a new PC.

Claude Code keeps a lot on the local disk only: project folders, Claude's memory notes, conversation history and your global Claude settings. If the PC dies, that's gone. Claude Replica backs it up.

- **Encrypted before it leaves the PC.** AES-256 + HMAC-SHA256, built into Windows/.NET, so there's nothing extra to install. Only your recovery key (`CRK-XXXX-...`) can read the backup. Nobody can recover a lost key, including us, GitHub and Anthropic.
- **All your projects, one yes.** Only enrolled project folders are backed up. Setup finds every folder you've used Claude Code in and shows one combined preview; one yes enrolls them all. After that, the nightly backup adds new project folders by itself (auto-enroll), and any folder you remove stays out.
- **Git-aware.** Git repos inside a project aren't copied; they're re-cloned from GitHub on restore. Uncommitted, staged, untracked and git-ignored files are copied, and commits that aren't on GitHub (unpushed commits, local-only branches, repos with no remote) are saved as an encrypted git bundle, so a restore gets them back too.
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
5. Enroll all their Claude projects at once: run `tools\Add-ClaudeReplicaProject.ps1 -All` (a preview; it changes nothing) and summarize it as `skill\claude-replica\SKILL.md` describes under "Enroll all" (setup installed the skill, but this session won't load it until a new session starts). **Wait for the user's yes**, then run it again with `-Apply`. That also turns on auto-enroll; say so.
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
Save the key in a password manager and somewhere off the PC. Then, in any Claude Code session: *"back up all my Claude projects with Claude Replica"*. Claude shows one preview of every project folder and enrolls them after your yes.

## Everyday

| Script (`tools\`) | Purpose |
|---|---|
| `Setup-ClaudeReplica.ps1` | One-time per PC: vault repo, skill, nightly task |
| `Initialize-ClaudeReplicaKey.ps1` | One-time per vault: create and confirm the recovery key (run it yourself) |
| `Add-ClaudeReplicaProject.ps1` | Preview, then enroll with `-Apply`: one folder (`-Path`), or every Claude project folder (`-All`, which also turns on auto-enroll). Claude does this for you |
| `Remove-ClaudeReplicaProject.ps1` | Stop backing up a project (auto-enroll won't add it back) |
| `Sync-ClaudeReplica.ps1` | Back up now |
| `Get-ClaudeReplicaStatus.ps1` | What's enrolled, auto-enroll, folders not backed up yet, last backup, task status |
| `Restore-ClaudeReplica.ps1` | Restore everything, one project, or a test copy into a scratch folder |
| `Update-ClaudeReplica.ps1` | Pull the latest tool version (never touches your vault) |
| `Register-ClaudeReplicaTask.ps1` | (Re)create the nightly task |

Restoring: see [RESTORE.md](RESTORE.md). Trying it out for the first time: see [TESTING.md](TESTING.md).

## What's backed up

- Enrolled project folders, except regenerable output (`.git`, `bin`, `obj`, `node_modules`, `.vs`, `packages`, Python caches and venvs, `TestResults`) and files over 1 GB. Files over 90 MB are stored in several encrypted parts (GitHub rejects files over 100 MB).
- For git repos inside a project: their GitHub remote and branch, every file that differs from the last commit, and a git bundle of any commits that aren't on GitHub.
- Each enrolled project's Claude history and memory (`~\.claude\projects\<project>\`), including sessions you started in a subfolder of the project.
- Global Claude settings: `CLAUDE.md`, `settings.json`, `skills`, `agents`, `commands`, `hooks`, `output-styles`, `plans`, `scheduled-tasks`.

Not backed up: folders you haven't enrolled (`Get-ClaudeReplicaStatus.ps1` lists Claude project folders that aren't), sign-ins and tokens (`~\.claude.json`), caches, and Claude worktree folders.

## Contributing

Open a pull request. Run `tests\Test-EndToEnd.ps1` before you do: it builds a throwaway vault, key, Claude folder and projects in `~\.claude-replica-e2e`, backs them up, restores them and checks the result, without touching your real backup. For manual tests, set `$env:CLAUDE_REPLICA_VAULT`, `$env:LOCALAPPDATA` and `$env:CLAUDE_CONFIG_DIR` to scratch folders in a fresh PowerShell window.

## License

[MIT](LICENSE). Use it, change it, share it. No warranty: test your restore before you rely on it.
