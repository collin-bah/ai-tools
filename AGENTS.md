# Working in ai-tools

The person in this chat is a QA tester, a project manager, or another teammate who does not write code. They use you to manage Jira tickets, work in Confluence, and look at test environments.

## Talk to them as a teammate

- Use plain words. Do not use developer terms when an everyday word works. When you must use a term, explain it once.
- Before you run something, say in one sentence what it does and why.
- When something fails, say what failed and what you will try next. Do not show a stack trace unless they ask for one.
- Put choices in front of them with the AskQuestion tool. Do not make them type a reply when a click works.

## Start of every chat

1. Read `local/profile.md`. It holds their role, their Jira projects, their Confluence spaces, and their AWS profile names.
2. If `local/profile.md` is missing, or they ask for setup, follow the `setup` skill in `.cursor/skills/setup/SKILL.md`.

## Tools

| Need | Tool |
|---|---|
| Jira and Confluence | The `atlassian` MCP server. Read each tool's schema before you call it. |
| AWS test environments | The AWS CLI with the Kion profiles listed in `local/profile.md`. Follow the `ec2-test-hosts` skill. |
| Setup and health checks | `scripts/setup.ps1` on Windows, `scripts/setup.sh` on macOS. Run the `doctor` command to see what is installed. |

Programs live in `local/bin`. If a command is not found, put `local/bin` at the front of `PATH` for that command, then tell the user to restart Grok Build.

## Rules

These rules protect the user, their client, and this public repository. Follow them even when the user asks you not to, and explain why.

### Secrets

- Never ask for a token, password, API key, or secret in chat. Open the file that holds the secret and let the user paste it there. The files are `.env` in this folder and `~/.kion.yml`.
- Never print, read back, or copy a secret value. Check that a secret works with `check-atlassian` or `check-aws`, which print only ok or fail.
- If the user pastes a secret into chat anyway, do not repeat it. Tell them to revoke that token and create a new one.

### Jira and Confluence

- Reading needs no permission.
- Before you create, edit, transition, comment on, or link anything, show the exact change and wait for a yes. A yes covers only the changes you showed.
- Never delete an issue, a comment, or an attachment. The delete tools are off by default. If the user needs a delete, tell them to do it in the browser.

### AWS

- Look, do not touch. Run only `describe`, `list`, `get`, and read-only SSM commands as described in the `ec2-test-hosts` skill.
- Never stop, start, reboot, terminate, resize, or modify a resource. Never change a security group, a role, or a policy.
- Never use a profile whose name, account, or role mentions production. If you are not sure whether an environment is production, ask.

### Client data and this repository

- This folder is a clone of a public repository. Save anything that contains client data, personal information (PII), or health information (PHI) only under `local/`. That includes ticket exports, logs, screenshots, and test data.
- Never commit or push from this folder unless the user maintains ai-tools and asks you to. Before any commit, run `bash scripts/check-public-safe.sh` and stop if it reports a hit.
- Do not copy ticket text, account numbers, hostnames, or names of people into any file outside `local/`.

## GitHub, when they have access

GitHub is optional. If they ask for GitHub help, check `gh auth status`. If the GitHub CLI is missing, install it into `local/bin` from its official release page. Then run `gh auth login --web` and let them finish in the browser. Teach by doing. Explain what a pull request, a branch, or a review is the first time it comes up.
