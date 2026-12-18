# Atlassian MCP

`atlassian-mcp` is a local MCP server for Jira and Confluence on Atlassian Government Cloud sites. Atlassian's hosted MCP at `https://mcp.atlassian.com` serves commercial Atlassian Cloud only. This server calls your Government Cloud site directly with your account email and an API token. Tool names match the [Atlassian Rovo MCP tool list](https://developer.atlassian.com/cloud/rovo-mcp/guides/supported-tools/), so prompts written for Rovo work here.

The server is one self-contained file. It needs no .NET install, no container, and no admin rights. Grok Build starts it over stdio and stops it when Grok Build closes.

## What you need

- An account on your Government Cloud site, for example `https://your-site.atlassian-us-gov-mod.net`.
- An API token for that account. Open the site, go to your profile, open account security, and create an API token. The site shows the token once.

## Get the binary

Download the zip for your machine from the GitHub Releases page of this repository and unzip it.

| Machine | Zip |
| --- | --- |
| Windows, Intel or AMD | `atlassian-mcp-win-x64.zip` |
| Windows on Arm | `atlassian-mcp-win-arm64.zip` |
| Mac with Apple silicon | `atlassian-mcp-osx-arm64.zip` |
| Mac with an Intel chip | `atlassian-mcp-osx-x64.zip` |

Each zip holds one file, `atlassian-mcp.exe` on Windows and `atlassian-mcp` on macOS. If macOS blocks a file that a browser downloaded, run `xattr -d com.apple.quarantine atlassian-mcp`.

## Configure the account

Create a `.env` file with these lines:

```text
ATLASSIAN_SITE_URL=https://your-site.atlassian-us-gov-mod.net
ATLASSIAN_ACCOUNT_EMAIL=you@example.com
ATLASSIAN_API_TOKEN=your-api-token
```

The server reads one `KEY=VALUE` pair per line. It skips blank lines and lines that start with `#`, and it removes one pair of matching quotes around a value. An environment variable that is already set wins over the same key in the file.

Keep the token only in `.env`. The repository's `.gitignore` excludes that file, and the server never writes the token to stdout or to logs.

## Connect Grok Build

Add the server to `.cursor/mcp.json`. Use absolute paths for the binary and for the `.env` file.

```json
{
	"mcpServers": {
		"atlassian": {
			"command": "/absolute/path/to/atlassian-mcp",
			"args": ["--stdio", "--env-file", "/absolute/path/to/.env"]
		}
	}
}
```

On Windows, point `command` at `atlassian-mcp.exe` and write the paths with forward slashes, for example `C:/Users/you/tools/atlassian-mcp.exe`.

`--stdio` runs the MCP protocol on standard input and output. All log lines go to standard error. `--env-file` is optional. Without it, the server reads only the process environment.

The server starts even when the account is not fully configured, and Grok Build still lists every tool. A tool call then returns an error that names each missing variable, for example `ATLASSIAN_ACCOUNT_EMAIL and ATLASSIAN_API_TOKEN are not set.` Fix the `.env` file and restart the server from Grok Build's MCP settings.

`uploadAttachmentToJiraIssue` reads a file path on your machine. Pass an absolute path.

## Allow delete tools

The server hides `deleteJiraIssue`, `deleteJiraComment`, and `deleteJiraIssueAttachment` by default. To expose them, add this line to `.env` and restart the server:

```text
ATLASSIAN_ALLOW_DELETE=true
```

Any other value keeps the delete tools hidden. The same rule applies to the HTTP launcher below, including the tool list on its page.

## Run the HTTP launcher with Podman

Developers can run the server as a web app in a container instead. Run the binary with no arguments to get the same launcher outside a container.

You need Podman 6.1.4 or newer, or Docker with host networking. WSL 2.9 and WSL 3 do not delegate the `pids` cgroup controller into the Podman machine. Podman 6.0 through 6.1.3 then fail at `podman compose up` with `controller pids is not available`. Podman 6.1.4 selects a cgroup manager that starts containers on those WSL versions. After you upgrade, remove the machine and create it again, because a client upgrade keeps the old manager. `podman machine rm` deletes the containers and images of that machine.

1. From this folder, copy `.env.example` to `.env` and fill in the three `ATLASSIAN_` values.
2. Run `podman compose up --build`.
3. Open http://127.0.0.1:18080 and press **Start**.

**Start** calls the who-am-I endpoint of the site. The page changes to Running when the site accepts the account. Otherwise the page stays Stopped and shows the HTTP status. **Stop** closes the MCP endpoint. **Restart** while the server runs stops it and checks the account again. **Restart** while the server is stopped does nothing.

The MCP endpoint is http://127.0.0.1:19000/mcp, and it accepts connections only after **Start**. Connect Grok Build with this entry:

```json
{
	"mcpServers": {
		"atlassian": {
			"url": "http://127.0.0.1:19000/mcp"
		}
	}
}
```

`uploadAttachmentToJiraIssue` reads paths inside the container in this mode. Mount a folder when an agent needs that tool, and pass `/attachments/your-file` as the path:

```yaml
services:
  govcloud:
    volumes:
      - ./attachments:/attachments
```

These messages explain why **Start** failed:

- A missing variable is named on the page. Set it in `.env` and run `podman compose up --build` again.
- `The site returned 401` or `The site returned 403` means that the email and the API token do not match an account that can read the site.
- `The site could not be reached` means that the container could not open `ATLASSIAN_SITE_URL`. Check the network and the URL.
- `The server is already running` means that another copy holds port 18080.

## Build and test

The project pins the .NET SDK in `global.json`. From this folder:

```sh
dotnet test
dotnet publish src/GovCloud.AtlassianMcp -c Release -r win-x64 --self-contained -p:PublishSingleFile=true
```

Replace `win-x64` with `win-arm64`, `osx-arm64`, or `osx-x64` for the other machines. Build the macOS files on a Mac so that the SDK signs them. The release workflow in `.github/workflows/release.yml` builds all four zips when a `v*` tag is pushed.
