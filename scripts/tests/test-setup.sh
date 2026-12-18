#!/usr/bin/env bash
# Exercises scripts/setup.sh against a throwaway repo and home folder. Needs node (or macOS) for the JSON steps.
# Never touches your real ~/.kion.yml, ~/.aws/config, shell profiles, .env, or .cursor/mcp.json.
# shellcheck disable=SC2034 # nl, rc1 and n are read inside the conditions that expect() evals
set -u

src="$(cd "$(dirname "$0")/.." && pwd -P)/setup.sh"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
repo="$root/repo"
home="$root/home"
mkdir -p "$repo/scripts" "$repo/.cursor" "$home"
cp "$src" "$repo/scripts/setup.sh"
repo=$(cd "$repo" && pwd -P)
home=$(cd "$home" && pwd -P)

failed=0
run() { out=$(bash "$repo/scripts/setup.sh" "$@" --home "$home" 2>&1); rc=$?; }
expect() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/     /'; failed=1; fi; }
backups() { find "$home" -name '*.bak-*' | wc -l | tr -d ' '; }
nl='
'

run env
expect "env creates .env with empty keys" '[ $rc = 0 ] && [ "$(cat "$repo/.env")" = "ATLASSIAN_SITE_URL=${nl}ATLASSIAN_ACCOUNT_EMAIL=${nl}ATLASSIAN_API_TOKEN=${nl}ATLASSIAN_ALLOW_DELETE=" ]'
secret="tok""en-value-0123456789"
printf 'ATLASSIAN_SITE_URL=https://site.example.com\nATLASSIAN_ACCOUNT_EMAIL=me@example.com\nATLASSIAN_API_TOKEN=%s' "$secret" > "$repo/.env"
run env
expect "env keeps existing values" 'case "$out" in "ok env"*) ;; *) false ;; esac && grep -q "$secret" "$repo/.env"'
run doctor
expect "doctor exits 0, prints 9 lines, never prints secrets" '[ $rc = 0 ] && [ "$(printf "%s\n" "$out" | wc -l | tr -d " ")" = 9 ] && case "$out" in *"$secret"*|*me@example.com*) false ;; *) true ;; esac'

printf '{"mcpServers":{"other":{"command":"x","args":["--one"],"env":{"K":"V"}}}}' > "$repo/.cursor/mcp.json"
run mcp-config
expect "mcp-config merges and keeps other servers" '[ $rc = 0 ] && node -e "
  const j = JSON.parse(require(\"fs\").readFileSync(process.argv[1], \"utf8\"));
  const a = j.mcpServers.atlassian, o = j.mcpServers.other;
  process.exit(o.command === \"x\" && o.args.length === 1 && o.env.K === \"V\" && a.command === process.argv[2] &&
    a.args.join(\" \") === \"--stdio --env-file \" + process.argv[3] ? 0 : 1)" "$repo/.cursor/mcp.json" "$repo/local/bin/atlassian-mcp" "$repo/.env"'
run mcp-config
expect "mcp-config rerun is a no-op" 'case "$out" in "ok mcp-config"*"already done)") ;; *) false ;; esac'
printf '{ not json' > "$repo/.cursor/mcp.json"
run mcp-config
expect "mcp-config refuses invalid JSON and leaves it alone" '[ $rc = 1 ] && [ "$(cat "$repo/.cursor/mcp.json")" = "{ not json" ]'

run path --dry-run
expect "path --dry-run changes nothing" 'case "$out" in *"dry run"*) ;; *) false ;; esac && [ ! -e "$home/.zprofile" ]'
run path
run path
expect "path appends one line per profile, once" '[ "$(grep -c "# ai-tools" "$home/.zprofile")" = 1 ] && case "$out" in "ok path"*"already done)") ;; *) false ;; esac'

run kion-config
expect "kion-config without --url fails" '[ $rc = 1 ] && [ ! -e "$home/.kion.yml" ]'
run kion-config --url https://kion.example.com
expect "kion-config creates skeleton" '[ "$(cat "$home/.kion.yml")" = "kion:${nl}  url: https://kion.example.com${nl}  api_key: \"\"${nl}  default_region: us-east-1${nl}favorites: []" ]'
run kion-config --url https://other.example.com
expect "kion-config never overwrites" 'grep -q kion.example.com "$home/.kion.yml" && ! grep -q other.example.com "$home/.kion.yml"'

run aws-profile --name team-prod --account 111122223333 --role Dev
rc1=$rc
run aws-profile --name team --account 111122223333 --role PRODAdmin
expect "aws-profile refuses prod in name or role" '[ $rc1 = 1 ] && [ $rc = 1 ] && [ ! -e "$home/.aws/config" ]'
run aws-profile --name bad --account 123 --role Dev
expect "aws-profile rejects a bad account id" '[ $rc = 2 ]'

run aws-profile --name sandbox --account 111122223333 --role "Read Only"
expect "aws-profile writes kion favorite" 'grep -q "^favorites:$" "$home/.kion.yml" && [ "$(sed -n "/^favorites:/,\$p" "$home/.kion.yml")" = "favorites:${nl}  - name: \"sandbox\"${nl}    account: \"111122223333\"${nl}    cloud_access_role: \"Read Only\"" ]'
expect "aws-profile writes aws profile" '[ "$(cat "$home/.aws/config")" = "[profile sandbox]${nl}credential_process = \"$repo/local/bin/kion\" favorite --credential-process sandbox${nl}region = us-east-1" ]'
n=$(backups)
run aws-profile --name sandbox --account 111122223333 --role "Read Only"
expect "aws-profile rerun is unchanged and makes no backups" 'case "$out" in *"favorite unchanged"*"profile unchanged"*) ;; *) false ;; esac && [ "$(backups)" = "$n" ]'

run aws-profile --name x-prod --account 444455556666 --role Admin --allow-prod
expect "--allow-prod permits prod and appends a second entry" '[ $rc = 0 ] && grep -q "name: \"x-prod\"" "$home/.kion.yml" && grep -q "^\[profile x-prod\]$" "$home/.aws/config" && [ "$(grep -c "^$" "$home/.aws/config")" = 1 ]'

sed -e 's/^    cloud_access_role: "Read Only"$/&\
    region: us-gov-west-1 # keep me/' "$home/.kion.yml" > "$home/k" && mv "$home/k" "$home/.kion.yml"
n=$(backups)
run aws-profile --name sandbox --account 777788889999 --role Dev
expect "aws-profile updates in place and keeps extra fields" '[ "$(sed -n "/name: \"sandbox\"/,/keep me/p" "$home/.kion.yml")" = "  - name: \"sandbox\"${nl}    account: \"777788889999\"${nl}    cloud_access_role: \"Dev\"${nl}    region: us-gov-west-1 # keep me" ] && [ "$(grep -c "name: \"sandbox\"" "$home/.kion.yml")" = 1 ]'
expect "aws-profile backs up only the file it changed" '[ "$(backups)" = $((n + 1)) ]'

run doctor
expect "doctor sees kion config and profiles" 'printf "%s\n" "$out" | grep -q "^needs-config kion-config .*api_key" && printf "%s\n" "$out" | grep -qx "ok aws-profiles sandbox,x-prod"'

run check-atlassian
expect "check-atlassian reports a reason without secrets" '[ $rc = 1 ] && case "$out" in fail*) ;; *) false ;; esac && case "$out" in *"$secret"*) false ;; *) true ;; esac'

# A fake aws in local/bin, which find_tool prefers. FAKE_AWS picks the failures, e.g. "start=denied send=accepted".
mkdir -p "$repo/local/bin"
cat > "$repo/local/bin/aws" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_AWS_LOG"
has() { case " $FAKE_AWS " in *" $1 "*) true ;; *) false ;; esac; }
fail() { echo "aws: [ERROR]: An error occurred ($1) when calling the $2 operation: User: arn:aws:sts::111122223333:assumed-role/Tester/me is not authorized" >&2; exit 254; }
case "$*" in
  --version*) echo "aws-cli/2.0.0 fake" ;;
  *describe-instance-information*) has describe=denied && fail AccessDeniedException DescribeInstanceInformation; printf 'i-0aaa\tConnectionLost\ni-0bbb\tOnline\n' ;;
  *describe-instances*) has ec2=denied && fail UnauthorizedOperation DescribeInstances; echo web-test-1 ;;
  *start-session*)
    has start=denied && fail AccessDeniedException StartSession
    printf '\nStarting session with SessionId: fake-session-1\n'
    has start=hang || printf 'Port 55555 opened for sessionId fake-session-1.\nWaiting for connections...\n'
    sleep 120 &
    echo $! > "$FAKE_AWS_PID"
    wait ;;
  *send-command*)
    has send=denied && fail AccessDeniedException SendCommand
    has send=accepted && { echo cmd-123; exit 0; }
    echo "aws: [ERROR]: An error occurred (InvalidParameters) when calling the SendCommand operation: Parameters provided in document are invalid or not supported." >&2
    exit 254 ;;
  *terminate-session*|*cancel-command*) ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$repo/local/bin/aws"
export FAKE_AWS='' FAKE_AWS_LOG="$root/aws-calls.log" FAKE_AWS_PID="$root/aws-session.pid"
run_ssm() { FAKE_AWS=$1; shift; : > "$FAKE_AWS_LOG"; rm -f "$FAKE_AWS_PID"; run check-ssm --profile tester "$@"; }
calls() { grep -c -- "$1" "$FAKE_AWS_LOG"; }
session_gone() { [ -s "$FAKE_AWS_PID" ] && ! kill -0 "$(cat "$FAKE_AWS_PID")" 2>/dev/null; }

run_ssm describe=denied
expect "check-ssm reports AccessDenied on describe and stops" '[ $rc = 1 ] && [ "$out" = "fail ssm-visible AccessDenied" ] && [ "$(calls start-session)" = 0 ]'

run_ssm '' --instance i-0aaa
expect "check-ssm refuses an --instance that is not Online" '[ $rc = 1 ] && [ "$out" = "ok ssm-visible 2 instances${nl}fail target i-0aaa is ConnectionLost" ] && [ "$(calls start-session)" = 0 ]'

run_ssm "start=denied send=denied"
expect "check-ssm reports AccessDenied on start-session and send-command, no account ids" '[ $rc = 1 ] && [ "$out" = "ok ssm-visible 2 instances${nl}fail port-forward AccessDenied${nl}fail read-commands AccessDenied" ]'

run_ssm ''
expect "check-ssm success names the first Online instance by its Name tag" '[ $rc = 0 ] && [ "$out" = "ok ssm-visible 2 instances${nl}ok port-forward web-test-1${nl}ok read-commands" ]'
expect "check-ssm terminates the session and kills the session process" '[ "$(calls "terminate-session .*--session-id fake-session-1")" = 1 ] && [ "$(calls "start-session .*--target i-0bbb")" = 1 ] && session_gone'
expect "check-ssm probes send-command with no commands parameter" '[ "$(calls "send-command .*--document-name AWS-RunShellScript --parameters {}")" = 1 ]'

run_ssm "ec2=denied send=accepted"
expect "check-ssm cancels a send-command the API unexpectedly accepted" '[ $rc = 1 ] && [ "$out" = "ok ssm-visible 2 instances${nl}ok port-forward i-0bbb${nl}fail read-commands probe unexpectedly accepted; cancelled cmd-123" ] && [ "$(calls "cancel-command --command-id cmd-123")" = 1 ]'

FAKE_AWS=start=hang; : > "$FAKE_AWS_LOG"; rm -f "$FAKE_AWS_PID"
bash "$repo/scripts/setup.sh" check-ssm --profile tester > "$root/term.out" 2>&1 &
pid=$!
for _ in $(seq 50); do [ -s "$FAKE_AWS_PID" ] && break; sleep 0.1; done
kill -TERM "$pid"
wait "$pid"
rc=$?
out=$(cat "$root/term.out")
expect "check-ssm cleans up when interrupted mid-session" '[ $rc = 130 ] && [ "$(calls "terminate-session .*--session-id fake-session-1")" = 1 ] && session_gone'

[ $failed = 0 ] && echo "ALL PASSED (bash $BASH_VERSION, $(uname -s))" || echo FAILED
exit $failed
