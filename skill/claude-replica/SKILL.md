---
name: claude-replica
description: The user's encrypted backup of their Claude Code setup (project folders, memory notes, conversation history, global Claude settings) to their private GitHub vault repo (Claude Replica). Use when the user asks to add or enroll this project or session in the backup/replica/sync, remove one, check backup status, run a backup now, or restore to a new or different PC.
---

# Claude Replica

Encrypted backup of the user's Claude Code environment. Two separate repos:
- The tool: normally `~\claude-replica` (a clone of the public repo `teameasi/claude-replica`). Scripts are in its `tools\` folder.
- The vault: the user's PRIVATE repo of encrypted data, normally cloned at `~\claude-replica-vault`. Never edit, commit to or push the vault by hand; only the scripts do.

If either isn't in the usual place, `%LOCALAPPDATA%\claude-replica\settings.json` has `toolPath` and `vaultPath`. Local state also lives in `%LOCALAPPDATA%\claude-replica`. In the commands below, replace `$HOME\claude-replica` with `toolPath` if it differs. If neither exists, Claude Replica isn't set up on this PC: point the user to the tool's README (`Setup-ClaudeReplica.ps1`), which they run themselves. A scheduled task, "Claude Replica Backup", runs `Sync-ClaudeReplica.ps1` nightly at 2 AM and skips the run when nothing changed.

What gets backed up for each enrolled project:
- Every file in the project folder, except regenerable folders (`.git`, `bin`, `obj`, `node_modules`, `.vs`, `packages`, `__pycache__`, `.venv`/`venv`, test output) and files over 95 MB.
- Git repos found inside the folder are NOT copied: their GitHub remote, branch and commit are recorded and a restore clones them. Only their uncommitted, untracked and git-ignored files are copied.
- The project's Claude history and memory: `~\.claude\projects\<path-key>\` (conversation `.jsonl` files and `memory\`).

Global, always included: `~\.claude\` `CLAUDE.md`, `settings.json`, `skills`, `agents`, `commands`, `hooks`, `output-styles`, `plans`, `scheduled-tasks`.

## Hard rules

- NEVER display, read, log or ask for the recovery key. Never run `Initialize-ClaudeReplicaKey.ps1` yourself; only the user runs it, in their own PowerShell window. Do not read the user's terminal while it may be on screen.
- NEVER pass `-Force` to `Sync-ClaudeReplica.ps1` or `Restore-ClaudeReplica.ps1` unless the user explicitly says to for that specific run.
- NEVER enroll anything without showing the user the preview and getting a clear yes.
- Do not search the user's PC beyond the project folder being enrolled. Ask first.
- If a sync stops with "STOPPED: the backup on GitHub was updated by ... another machine", explain it and stop. Moving work between machines is a phase II feature; do not work around it.

## Enroll "this project" or "this session"

A session belongs to its project folder (the session's working directory). Enrolling a session means enrolling that folder; every session in the folder is then covered.

1. Identify the folder: the session's working directory, unless the user named another.
2. Run the preview (changes nothing):
   `powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\claude-replica\tools\Add-ClaudeReplicaProject.ps1" -Path "<folder>"`
3. If it says CANNOT ENROLL (already enrolled, inside an enrolled project, or contains one), tell the user and stop. Being inside an enrolled project means it is already backed up; say so.
4. Summarize the preview for the user in plain words:
   - file count and size, and the largest files
   - each git repo found: its remote and whether everything is pushed. Flag NO REMOTE, unpushed commits and branches with no upstream; offer to push, but don't push without a yes.
   - possible secrets (`.env`, `.pfx`, keys...): they WILL be backed up, encrypted. Ask whether that's OK or whether to exclude them.
   - anything that looks like build output the defaults missed, such as `dist` or `out`. Suggest `-ExcludeDirs` only for content that can be regenerated. Dynamics solution zips and other exported packages are NOT regenerable: keep them.
   - client or employer material: it will go, encrypted, to the user's vault repo. Mention it once so they can decide; don't argue it. If the user has already said this is fine (check memory), skip it.
5. Wait for a clear yes. Then re-run the same command with `-Apply` (plus any agreed `-ExcludeDirs`).
6. Run a backup now: `powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\claude-replica\tools\Sync-ClaudeReplica.ps1"` and report the "Backup complete" line and any WARNING lines.

## Other requests

- Status: run `Get-ClaudeReplicaStatus.ps1` and summarize.
- Back up now: run `Sync-ClaudeReplica.ps1`.
- Stop backing up a project: confirm with the user, then `Remove-ClaudeReplicaProject.ps1 -Name "<name>"`, then sync.
- Update the tool: `Update-ClaudeReplica.ps1` (pulls the tool only; never touches the vault).
- Restore to a new PC: follow `RESTORE.md` in the tool folder step by step with the user. The user enters the recovery key at the prompt themselves.
- Test that restore works: `Restore-ClaudeReplica.ps1 -TargetRoot "<empty scratch folder>"`. It writes only under that folder.

## Using restored conversation history

After a restore, earlier conversations for a project are `.jsonl` files in `~\.claude\projects\<path-key>\`. They may not appear in the app's sidebar. When the user asks about past work ("why did we pin SSMS?"), search those files with Grep for keywords and read only the relevant parts. Each line is one JSON message.
