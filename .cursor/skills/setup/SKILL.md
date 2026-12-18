---
name: setup
description: Set up ai-tools for a new user or finish a partial setup. Installs tools into local/bin, connects the Jira and Confluence MCP server, configures AWS access through Kion, and writes local/profile.md. Use when the user says "set me up", asks for setup or onboarding, or local/profile.md is missing.
---

# Setup

The user does not write code. Do the work yourself, explain each step in one plain sentence, and ask with AskQuestion whenever a click can replace typing. Setup can be run many times. Every step checks first and skips what is done.

## How to run the script

- Windows: `powershell -ExecutionPolicy Bypass -File scripts/setup.ps1 <command>`
- macOS: `bash scripts/setup.sh <command>`

Run every command from the repository root.

## 1. See what is done

Run `doctor`. Each line starts with `ok`, `missing`, or `needs-config`. Tell the user in two or three sentences what is already set up and what is left. Skip every later step whose parts are all `ok`.

## 2. Ask what they need

Ask both questions in one AskQuestion call.

- Their role: QA or tester, project manager, business analyst, or other.
- What to connect, with multiple selection allowed: Jira and Confluence (recommended), and AWS test environments through Kion.

## 3. Install the tools

1. Run `tools`. Report which tools installed and which failed, in plain words. A failed download is often a company network block. Say so, and continue with the parts that worked.
2. Run `path`. Tell the user that Grok Build needs a restart at the end of setup. Until the restart, put `local/bin` at the front of `PATH` in every command you run.

## 4. Connect Jira and Confluence

1. Ask for their Atlassian site address. They can copy it from the browser address bar when Jira is open. Keep only the scheme and host, for example `https://your-site.atlassian-us-gov-mod.net`.
2. Ask for the email address they use to sign in to that site.
3. Run `env`. It creates `.env` and prints its path. Write the site address into `ATLASSIAN_SITE_URL` and the email into `ATLASSIAN_ACCOUNT_EMAIL`. Do not touch `ATLASSIAN_API_TOKEN`.
4. Tell them how to create an API token. On the Atlassian site, select the profile picture, then **Manage account**, then **Security**, then **Create and manage API tokens**. Select **Create API token**, name it `ai-tools`, and copy it. The site shows the token only once.
5. Open `.env` in the editor with a link to the file. Ask them to paste the token after `ATLASSIAN_API_TOKEN=` and save. Wait until they say it is done. Never ask for the token in chat.
6. Run `check-atlassian`. If it prints `fail 401` or `fail 403`, the email and the token do not match. Have them create a new token and paste it again.
7. Run `mcp-config`. Then ask them to open **Grok Build Settings**, go to **Tools & MCP**, and turn on the `atlassian` server. Wait for them to confirm.
8. Call `getJiraCurrentUser` through the `atlassian` server. Greet them by their display name.
9. Call `listJiraProjects`. Ask with AskQuestion, multiple selection allowed, which projects they work in. Ask the same for Confluence spaces with `listConfluenceSpaces`.

## 5. Connect AWS through Kion

Skip this step if they did not ask for AWS.

1. Ask for their Kion address. They can copy it from the browser address bar when Kion is open.
2. Run `kion-config --url <address>`. It creates `~/.kion.yml`.
3. Ask how they sign in to Kion. If they use an app API key, tell them how to create one. In Kion, select the profile icon, then **App API Keys**, then **Add**. Open `~/.kion.yml` and ask them to paste the key after `api_key:` and save. If they sign in with single sign-on and have no API key option, tell them to ask a developer on the team for the SAML settings for `~/.kion.yml`, then stop this step.
4. Ask which environments they test in, for example dev and test. For each environment, ask them to look in Kion for the account number and the cloud access role name. Then run `aws-profile --name <environment> --account <account number> --role <role name>`. The script refuses production. Do not pass `--allow-prod`.
5. Run `check-aws --profile <name>` for each environment. If Kion opens a browser to sign in, tell them to finish there.
6. Run `check-ssm --profile <name>` for each environment. Tell them in one sentence per environment what they can do. `port-forward` means they can open a test app through a tunnel. `read-commands` means you can check server health and logs for them. If a line fails, say that the owner of their Kion project grants that access.

## 6. Write the profile

Write `local/profile.md` with this shape. Do not write tokens, keys, or account numbers in it.

```markdown
# Profile

- Role: <role>
- Atlassian site: <site address>
- Jira projects: <KEY> (<name>), ...
- Confluence spaces: <KEY> (<name>), ...

## AWS environments

| Profile | Environment | Notes |
|---|---|---|
| <name> | <dev or test> | <anything they told you> |
```

## 7. Finish

1. Run `doctor` again, and report anything that is still not `ok`.
2. Tell them to restart Grok Build now.
3. Give three example requests that fit their role and their projects. For a tester, include one about test cases and one about a test server. For a project manager, include one about sprint status and one about a Confluence page.
