# Restoring Claude Replica

**You need your recovery key.** It looks like `CRK-XXXX-XXXX-...` (13 groups). Case and dashes don't matter, and 0/1/8 are read as O/I/B. Without the key nothing can be restored, and nobody can recover it for you.

## On a new or replacement PC

1. Install the tools (PowerShell). Encryption is built into Windows, so nothing else is needed:
   ```powershell
   winget install --id Git.Git --exact
   winget install --id GitHub.cli --exact
   winget install --id Anthropic.Claude --exact
   ```
   Close and reopen PowerShell so the new commands are found.
2. Sign in to GitHub with the account that owns your vault: `gh auth login`.
3. Get the tool and run setup. Setup finds your existing vault on GitHub and clones it (add `-Owner <org>` if your vault lives in an organization):
   ```powershell
   gh repo clone teameasi/claude-replica "$HOME\claude-replica"
   & "$HOME\claude-replica\tools\Setup-ClaudeReplica.ps1"
   ```
   Do NOT run `Initialize-ClaudeReplicaKey.ps1` here. It refuses unless given `-Force`, and `-Force` throws the backup away and starts over with a new key.
4. Optional but recommended, a dry run first: restore into an empty scratch folder and look around. It asks for your key.
   ```powershell
   & "$HOME\claude-replica\tools\Restore-ClaudeReplica.ps1" -TargetRoot "$HOME\replica-test"
   ```
5. The real restore. It asks for the recovery key, clones your git repos, puts every file back, and puts Claude's memory and conversation history where Claude Code expects them. If your Windows username or folder paths differ, history folders are renamed to match automatically.
   ```powershell
   & "$HOME\claude-replica\tools\Restore-ClaudeReplica.ps1"
   ```
   Existing files are left alone. Add `-Force` only if you want the backup to overwrite them.
   A full restore also saves the key on this PC (locked to your Windows login) and makes this PC the one allowed to push backups, so the nightly task that setup registered just works.
6. Open the Claude app, sign in, and start sessions in the restored project folders.

## What comes back, and what doesn't

Comes back: project files, uncommitted and untracked work inside repos, git repos (cloned from GitHub at their backed-up branch), Claude memory notes, conversation history files, global Claude settings, skills, agents, commands, hooks, plans and scheduled-task definitions.

Does not come back:
- Sign-ins: the Claude app, GitHub, and MCP connectors and their tokens (`~\.claude.json` is not backed up because it holds tokens). Reconnect them.
- Repo commits that were never pushed to GitHub. The nightly log warns about these.
- Claude worktree folders (`.claude\worktrees`). Push their branches to keep that work.
- Old conversations probably won't show in the app sidebar, but their files are there and Claude can search them (the claude-replica skill explains how).

## Two machines

Each backup records which PC made it. If another PC wrote the backup since this PC's last run, the nightly sync stops and changes nothing, so it can't overwrite that work. A full restore makes the restoring PC the active one. A proper "switch machines" flow is planned.
