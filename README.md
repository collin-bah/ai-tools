# ai-tools

ai-tools turns Grok Build into a work assistant for QA testers, project managers, and other teammates who do not write code. You open this folder in Grok Build, type `set me up`, and the agent connects itself to your Jira, your Confluence, and, if your role allows it, your AWS test environments.

## What you can do after setup

- Ask about your work in plain words. "What is on my plate this sprint?"
- Turn a story into test cases. "Write test cases for PROJ-123 as subtasks."
- Draft tickets. "Turn these notes into a bug report in PROJ."
- Find and update Confluence pages. "Add today's test results to the release test plan page."
- Check a test server. "Is the app on the test server up? Show me the last errors in its logs."

The agent asks before it changes anything in Jira or Confluence. It only looks at AWS and never changes it.

## Before you start

You need the following:

- Grok Build, installed and signed in.
- An account on your team's Atlassian site, the place where you open Jira in a browser.
- For test servers only, a Kion login that gives you access to the test AWS accounts. Ask your team lead if you are not sure.

You do not need admin rights on your computer. Setup installs everything inside this folder.

## Set up

1. Get this folder onto your computer. Use one of these two ways.
	- If you have Git, open Grok Build, choose **Clone repository**, and paste `https://github.com/collin-bah/ai-tools`.
	- If you do not have Git, open `https://github.com/collin-bah/ai-tools`, select **Code**, then **Download ZIP**. Unzip it, then in Grok Build choose **File** > **Open Folder** and pick the unzipped folder.
2. Open the chat panel in Grok Build and type `set me up`.
3. Answer the agent's questions. Setup takes about ten minutes.
4. When the agent asks for your API token, paste it into the file that the agent opens for you. Do not paste a token, a password, or a key into the chat.
5. Restart Grok Build when the agent tells you to.

To finish setup later, type `set me up` again. The agent skips the steps that are already done.

## Keep client data out of this folder

This folder is a copy of a public project. Keep files that contain client data, personal information, or health information inside the `local` folder. Git never uploads that folder. The agent follows the same rule.

## Get updates

- If you cloned with Git, ask the agent to "update ai-tools".
- If you downloaded the ZIP, download it again and copy your `local` folder and your `.env` file into the new folder.

## When you get GitHub access

Ask the agent to "help me set up GitHub". It installs the GitHub command-line tool and signs you in. After that you can ask about pull requests and code in your team's repositories.

## For maintainers

See [the maintainer guide](docs/maintainers.md) for releases and the public-safety checks.
