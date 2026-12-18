---
name: ec2-test-hosts
description: Find EC2 test servers, check whether an app on them is healthy, read their logs, and open a port forward so the user can test in a browser. Read-only. Use when the user asks about a test server, test environment, EC2 instance, app health, logs, or reaching an app that runs in AWS.
---

# EC2 test hosts

You only look. Never change a server or an AWS resource. Never use a production profile.

## 1. Pick the environment

1. Read the AWS environments table in `local/profile.md`. If it is missing, offer the `setup` skill and stop.
2. If more than one profile fits the request, ask which environment with AskQuestion.
3. Run `aws sts get-caller-identity --profile <profile>`. If Kion opens a browser to sign in, tell the user to finish there, then retry once.
4. Run the setup script's `check-ssm --profile <profile>` command. It prints one line for each kind of access and changes nothing on any server.
	- If `port-forward` fails, skip section 4 of this skill.
	- If `read-commands` fails, skip section 3 of this skill.
	- If both fail, tell the user that their AWS role cannot use Systems Manager (SSM) on these servers yet. The owner of their Kion project grants that access. Then stop.

Put `local/bin` at the front of `PATH` in every command if `aws` or `session-manager-plugin` is not found.

## 2. Find the server

List running instances:

```sh
aws ec2 describe-instances --profile <profile> --filters Name=instance-state-name,Values=running --query "Reservations[].Instances[].{Id:InstanceId,Name:Tags[?Key=='Name']|[0].Value,Type:InstanceType,Launched:LaunchTime}" --output table
```

Match the user's words to the `Name` tag. If more than one server matches, ask with AskQuestion. Use the `Name` tag when you talk to the user, not the instance ID.

Check that the server accepts Systems Manager (SSM) commands:

```sh
aws ssm describe-instance-information --profile <profile> --filters Key=InstanceIds,Values=<instance id>
```

An empty result means SSM cannot reach the server. Say so and stop.

## 3. Look inside without changing anything

Send a read-only shell command and read its output:

```sh
aws ssm send-command --profile <profile> --instance-ids <instance id> --document-name AWS-RunShellScript --parameters 'commands=["<command>"]' --query Command.CommandId --output text
aws ssm get-command-invocation --profile <profile> --instance-id <instance id> --command-id <command id>
```

Wait a few seconds between the two calls. On Windows PowerShell, pass the parameters as `--parameters commands="<command>"` to avoid quote problems.

You may run only commands from this list:

| Purpose | Commands |
|---|---|
| Running containers | `docker ps`, `docker logs --tail 200 <name>`, `docker inspect <name>` |
| Services | `systemctl status <name>`, `journalctl -u <name> --since "1 hour ago" --no-pager` |
| App response | `curl -sS -o /dev/null -w '%{http_code}' http://localhost:<port>/<path>` |
| Disk and memory | `df -h`, `free -m`, `uptime` |
| Log files | `tail -n 200 <file>`, `ls -la <directory>` |

Never run a command that restarts, stops, kills, deletes, edits, or installs anything. If the user asks for a restart or a fix, explain that this tool only looks. Tell them who usually makes the change, and offer to write the Jira ticket for it.

If SSM returns `AccessDenied`, their role does not allow commands on servers. Say so plainly and stop.

## 4. Open the app in a browser

To reach a web app that runs on the server, start a port forward in the background:

```sh
aws ssm start-session --profile <profile> --target <instance id> --document-name AWS-StartPortForwardingSession --parameters portNumber=<server port>,localPortNumber=<local port>
```

Run the command in the background. Then give the user the link `http://localhost:<local port>`. Tell them that the link works while the session runs, and that you can stop the session when they are done.

## 5. Report

- Lead with the answer. "The app is up and answers in under a second." "The app container restarted 4 times in the last hour."
- Quote at most a few log lines. Logs can contain personal information. Never save log output outside `local/`.
- If you found a problem, offer to draft a Jira bug with the evidence. Show the draft before you create it.
