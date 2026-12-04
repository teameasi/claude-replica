# Testing Claude Replica fresh

Thanks for trying it. This takes about 15 minutes. You'll set it up, back up one small project, and prove you can restore it.

**Before you start:** pick a small, low-stakes project folder you've used with Claude Code. Have a password manager ready for the recovery key.

## Easiest: let Claude do it

Open a Claude Code session in your test project folder and paste this prompt. Claude does the setup and tells you when it's your turn. You only sign in to GitHub, create your recovery key, and approve the enrollment preview.

```text
Please set up Claude Replica for me from the public repo https://github.com/teameasi/claude-replica. Read its README.md and TESTING.md first and follow them. Then:

1. Check whether Git and the GitHub CLI are installed; install them with winget if not.
2. Check `gh auth status`. If I'm not signed in, stop and tell me to run `gh auth login` in my own PowerShell window. I'll tell you when it's done.
3. Clone the repo to `$HOME\claude-replica` and run `tools\Setup-ClaudeReplica.ps1`. Show me what it created, including the private vault repo.
4. Stop, and tell me to run `Initialize-ClaudeReplicaKey.ps1` myself in my own PowerShell window. Never run it yourself, never ask for my key, and don't read my terminal while it's open. I'll say "key is done".
5. Then follow the claude-replica skill's instructions (`$HOME\.claude\skills\claude-replica\SKILL.md`) to enroll this project folder. Show me the preview and wait for my yes before enrolling.
6. Run the first backup, then test-restore it into `$HOME\replica-test` and tell me whether the files came back.
```

To keep your vault in a GitHub organization instead of your own account, add "use `-Owner <org>` when running setup" to step 3. You need permission to create repos in that org.

The prompt names the skill file because Claude only picks up a newly installed skill when a new session starts. In later sessions, just say "add this project to my Claude Replica backup".

If you'd rather do it by hand, follow steps 1 to 4 below. Steps 5 and 6 apply either way.

## 1. Install and set up

Follow **Install** in [README.md](README.md): install Git and GitHub CLI, `gh auth login`, clone this repo, and run `Setup-ClaudeReplica.ps1`.

Check that a private repo named `claude-replica-vault` now exists under your GitHub account (or org).

## 2. Create your recovery key

Run `Initialize-ClaudeReplicaKey.ps1` in your own PowerShell window, not through Claude. Read the warning, save the key, and confirm the last 6 characters.

## 3. Enroll a project

Open a Claude Code session in your test project and say:

> add this project to my Claude Replica backup

Claude should show a preview (file count, git repos, possible secrets) and wait for your yes before enrolling. Then it runs the first backup.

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
