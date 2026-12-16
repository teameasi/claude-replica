---
name: claude-replica
description: The user's encrypted backup of their Claude Code setup (project folders, memory notes, conversation history, global Claude settings) to their private GitHub vault repo (Claude Replica). Use when the user asks to back up all their projects, add or enroll this project or session in the backup/replica/sync, remove one, turn auto-enroll on or off, check backup status, run a backup now, or restore to a new or different PC.
---

# Claude Replica

Encrypted backup of the user's Claude Code environment. Two separate repos:
- The tool: normally `~\claude-replica` (a clone of the public repo `teameasi/claude-replica`). Scripts are in its `tools\` folder.
- The vault: the user's PRIVATE repo of encrypted data, normally cloned at `~\claude-replica-vault`. Never edit, commit to or push the vault by hand; only the scripts do.

If either isn't in the usual place, `%LOCALAPPDATA%\claude-replica\settings.json` has `toolPath` and `vaultPath`. Local state also lives in `%LOCALAPPDATA%\claude-replica`. In the commands below, replace `$HOME\claude-replica` with `toolPath` if it differs. If neither exists, Claude Replica isn't set up on this PC: point the user to the tool's README (`Setup-ClaudeReplica.ps1`), which they run themselves. A scheduled task, "Claude Replica Backup", runs `Sync-ClaudeReplica.ps1` nightly at 2 AM and skips the run when nothing changed.

Only enrolled project folders are backed up. With auto-enroll on (the user turns it on by approving "enroll all"), the nightly backup also enrolls new folders Claude Code has been used in, and reports them as `AUTO-ENROLLED:` lines.

What gets backed up for each enrolled project:
- Every file in the project folder, except regenerable folders (`.git`, `bin`, `obj`, `node_modules`, `.vs`, `packages`, `__pycache__`, `.venv`/`venv`, test output) and files over 1 GB. Files over 90 MB are stored in parts.
- Git repos found inside the folder are NOT copied whole: their remote and branch are recorded and a restore clones them. Every file that differs from the last commit (edited, staged, untracked, git-ignored) is copied. Commits that aren't on GitHub (unpushed, local-only branches, a repo with no remote) are saved as an encrypted git bundle and put back on restore.
- The project's Claude history and memory: `~\.claude\projects\<path-key>\` (conversation `.jsonl` files and `memory\`), plus the history of sessions started in a subfolder of the project.

Global, always included: `~\.claude\` `CLAUDE.md`, `settings.json`, `skills`, `agents`, `commands`, `hooks`, `output-styles`, `plans`, `scheduled-tasks`.

## Hard rules

- NEVER display, read, log or ask for the recovery key. Never run `Initialize-ClaudeReplicaKey.ps1` yourself; only the user runs it, in their own PowerShell window. Do not read the user's terminal while it may be on screen.
- NEVER pass `-Force` to `Sync-ClaudeReplica.ps1` or `Restore-ClaudeReplica.ps1` unless the user explicitly says to for that specific run.
- NEVER enroll anything without showing the user the preview and getting a clear yes. (Auto-enroll is the exception the user already approved, once, by saying yes to "enroll all".)
- Do not search the user's PC beyond the project folders being enrolled. Ask first. (`-All` reads only Claude's own history folder to find project folders; that's part of the request.)
- If a sync stops with "STOPPED: the backup on GitHub was updated by ... another machine", explain it and stop. Moving work between machines is a phase II feature; do not work around it.

## Enroll all (the normal first step, and "back up all my projects")

1. Run the preview (changes nothing):
   `powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\claude-replica\tools\Add-ClaudeReplicaProject.ps1" -All`
   It lists every folder Claude Code has been used in, then a full preview for each new one.
2. Summarize it in one short table (project, folder, size, git state, notes), then only what needs a decision:
   - folders it skipped and why (a parent folder holding several projects, home, temp), and folders already covered
   - possible secrets, build output the defaults missed, and NO REMOTE repos, as in step 4 below
   - that saying yes also turns on auto-enroll: new Claude project folders get added at the nightly backup. Offer `-NoAutoEnroll` if they'd rather not.
3. Wait for a clear yes. If they want some folders left out, add `-Skip "<folder>","<folder>"` (also keeps auto-enroll from adding them). For per-project `-ExcludeDirs`, enroll that project on its own with `-Path` first, then run `-All`.
4. Re-run with `-All -Apply` (plus any `-Skip` / `-NoAutoEnroll`), then run a backup now (step 6 below).

## Enroll "this project" or "this session"

A session belongs to its project folder (the session's working directory). Enrolling a session means enrolling that folder; every session in the folder is then covered.

1. Identify the folder: the session's working directory, unless the user named another.
2. Run the preview (changes nothing):
   `powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\claude-replica\tools\Add-ClaudeReplicaProject.ps1" -Path "<folder>"`
3. If it says CANNOT ENROLL (already enrolled, inside an enrolled project, or contains one), tell the user and stop. Being inside an enrolled project means it is already backed up; say so.
4. Summarize the preview for the user in plain words:
   - file count and size, and the largest files
   - each git repo found: its remote and whether everything is on GitHub. Commits that aren't are saved in the backup as a git bundle, so they're protected; still mention NO REMOTE repos and offer to push, but don't push without a yes.
   - possible secrets (`.env`, `.pfx`, keys...): they WILL be backed up, encrypted. Ask whether that's OK or whether to exclude them.
   - anything that looks like build output the defaults missed, such as `dist` or `out`. Suggest `-ExcludeDirs` only for content that can be regenerated. Dynamics solution zips and other exported packages are NOT regenerable: keep them.
   - client or employer material: it will go, encrypted, to the user's vault repo. Mention it once so they can decide; don't argue it. If the user has already said this is fine (check memory), skip it.
5. Wait for a clear yes. Then re-run the same command with `-Apply` (plus any agreed `-ExcludeDirs`).
6. Run a backup now: `powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\claude-replica\tools\Sync-ClaudeReplica.ps1"` and report the "Backup complete" line and any WARNING lines.

## Other requests

- Status: run `Get-ClaudeReplicaStatus.ps1` and summarize. If it lists folders "Not backed up yet", offer "enroll all".
- Back up now: run `Sync-ClaudeReplica.ps1`. Mention any `AUTO-ENROLLED:` lines.
- Stop backing up a project: confirm with the user, then `Remove-ClaudeReplicaProject.ps1 -Name "<name>"`, then sync. Auto-enroll won't add it back.
- Turn auto-enroll on or off: `Add-ClaudeReplicaProject.ps1 -All -Apply` turns it on (after a preview and yes, since it also enrolls anything new); `-All -Apply -NoAutoEnroll` turns it off.
- Update the tool: `Update-ClaudeReplica.ps1` (pulls the tool only; never touches the vault).
- Restore to a new PC: follow `RESTORE.md` in the tool folder step by step with the user. The user enters the recovery key at the prompt themselves.
- Test that restore works: `Restore-ClaudeReplica.ps1 -TargetRoot "<empty scratch folder>"`. It writes only under that folder.

## Using restored conversation history

After a restore, earlier conversations for a project are `.jsonl` files in `~\.claude\projects\<path-key>\`. They may not appear in the app's sidebar. When the user asks about past work ("why did we pin SSMS?"), search those files with Grep for keywords and read only the relevant parts. Each line is one JSON message.
