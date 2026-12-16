# Testing Claude Replica fresh

Thanks for trying it. This takes about 15 minutes. You'll set it up, back up one small project, and prove you can restore it.

**Before you start:** pick a small, low-stakes project folder you've used with Claude Code. Have a password manager ready for the recovery key.

## Easiest: let Claude do it

Open a Claude Code session in your test project folder and say:

> Set me up with Claude Replica: https://github.com/teameasi/claude-replica

Claude reads the repo, does the setup, and tells you when it's your turn. You only sign in to GitHub, create your recovery key, and approve one preview of all your Claude projects. To keep your vault in a GitHub organization instead of your own account, add "put my vault in the `<org>` organization" (you need permission to create repos there).

Only enrolled projects are backed up. Approving that preview enrolls every folder you've used Claude Code in and turns on auto-enroll, so new project folders are added at the nightly backup without asking again.

If you'd rather do it by hand, follow steps 1 to 4 below. Steps 5 and 6 apply either way.

## 1. Install and set up

Follow **Install** in [README.md](README.md): install Git and GitHub CLI, `gh auth login`, clone this repo, and run `Setup-ClaudeReplica.ps1`.

Check that a private repo named `claude-replica-vault` now exists under your GitHub account (or org).

## 2. Create your recovery key

Run `Initialize-ClaudeReplicaKey.ps1` in your own PowerShell window, not through Claude. Read the warning, save the key, and confirm the last 6 characters.

## 3. Enroll your projects

Open a Claude Code session and say:

> back up all my Claude projects with Claude Replica

Claude should show one preview covering every folder you've used Claude Code in (file counts, git repos, possible secrets, anything it skipped) and wait for your yes before enrolling. Then it runs the first backup. Check that every project you expect is listed; if one is missing, please report it.

## 4. Prove the restore works

```powershell
& "$HOME\claude-replica\tools\Restore-ClaudeReplica.ps1" -TargetRoot "$HOME\replica-test"
```
Look inside `$HOME\replica-test`. Your project files and its Claude history should be there. This writes only into that folder. Delete it when you're done.

## 5. Check status the next day

```powershell
& "$HOME\claude-replica\tools\Get-ClaudeReplicaStatus.ps1"
```
After 2 AM you should see a run in the log. It says "No activity" if you didn't touch the project, which is correct.

## Please report

Open an issue in this repo (or tell whoever sent you here):
- any error text, plus the latest log from `%LOCALAPPDATA%\claude-replica\logs`
- anything in the docs or Claude's wording that confused you
- whether Windows Defender or other security software complained

**Never paste your recovery key anywhere**, including in issues or to Claude. Nobody will ever ask for it.

## Removing it

```powershell
Unregister-ScheduledTask -TaskName 'Claude Replica Backup' -Confirm:$false
```
Then delete `$HOME\claude-replica`, `$HOME\claude-replica-vault`, `%LOCALAPPDATA%\claude-replica` and `~\.claude\skills\claude-replica`, and delete the vault repo on GitHub if you don't want it.
