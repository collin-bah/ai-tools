# Maintain ai-tools

This guide is for the person who maintains ai-tools. End users never need it.

## Keep the repository public-safe

The repository is public. It must never contain secrets, personal information (PII), health information (PHI), or client-confidential details such as client names, account numbers, hostnames, or ticket text.

1. Install the git hooks once per clone:

	```sh
	bash scripts/install-maintainer-hooks.sh
	```

	The `pre-commit` hook scans staged files. The `pre-push` hook scans every commit in the history.
2. Put client, agency, and system names in `local/denylist.txt`, one term per line. The scanner treats each line as a case-insensitive match. Git ignores `local/`, so the list never leaves your machine. A committed list would publish the names it protects.
3. Run a full scan before you publish:

	```sh
	bash scripts/check-public-safe.sh --history
	```

The `safety` workflow runs the same scan and gitleaks on every push and pull request. CI has no `local/denylist.txt`, so only your hooks check those terms.

If a line is a justified exception, add `public-safe:allow` to the line. Fix the rule instead when the hit is a false positive that could recur.

## Publish a release

Setup downloads the MCP server and Kion CLI from the latest GitHub release. Until the first release exists, setup builds them from source, and that needs the .NET 10 SDK and Go.

1. Tag the commit:

	```sh
	git tag v0.1.0
	git push origin v0.1.0
	```

2. Watch the `release` workflow. It runs the server tests, builds `atlassian-mcp-<rid>.zip` and `kion-<rid>.zip` for `win-x64`, `win-arm64`, `osx-arm64`, and `osx-x64`, and attaches them to the release.

The workflow builds Kion CLI from the tag and commit in `KION_TAG` and `KION_COMMIT`. To upgrade Kion, change both values in `.github/workflows/release.yml`.

## Test the setup scripts

```sh
powershell -ExecutionPolicy Bypass -File scripts/tests/test-setup.ps1 -Shell powershell
bash scripts/tests/test-setup.sh
bash scripts/tests/test-check-public-safe.sh
```

The tests use a temporary home folder. They do not change your `~/.kion.yml`, your `~/.aws/config`, or your `PATH`.

## Test the MCP server

```sh
cd servers/atlassian-mcp
dotnet test
```
