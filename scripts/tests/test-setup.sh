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

[ $failed = 0 ] && echo "ALL PASSED (bash $BASH_VERSION, $(uname -s))" || echo FAILED
exit $failed
