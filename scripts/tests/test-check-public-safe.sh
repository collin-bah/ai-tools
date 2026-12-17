#!/usr/bin/env bash
# Exercises scripts/check-public-safe.sh in a throwaway git repo.
# Fixture secrets are assembled at runtime so this file itself scans clean.
set -u

scanner="$(cd "$(dirname "$0")/.." && pwd -P)/check-public-safe.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work" || exit 1
git init -q .
git config user.name test
git config user.email test@example.com
mkdir -p local

failed=0
expect() { if [ "$2" = 0 ]; then echo "PASS $1"; else echo "FAIL $1"; printf '%s\n' "$3" | sed 's/^/     /'; failed=1; fi; }

key="AKIA""ZQ3K7L2M9N4P6R8T"
acct="4041""72650931"
atl="ATATT3xFfGF0""aB12cD34eF56"
jwt="eyJ""hbGciOiJIUzI1NiJ9.eyJ""zdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"

cat > pos.txt <<EOF
-----BEGIN RSA PRIVATE ${key:0:0}KEY-----
aws_access_key_id = $key
role arn:aws-us-gov:iam::$acct:role/Dev
account: $acct
instance i-0a1b${acct:0:0}2c3d4e5f60718
contact jane.doe@agency-mail${acct:0:0}.com
ssn 123-45-${acct:0:0}6780
call 202-456-${acct:0:0}1111
host 10.12.${acct:0:0}34.56
portal.agency${acct:0:0}.gov
bearer $jwt
ATLASSIAN_API_TOKEN=$atl
Meeting with the Contoso team
EOF
printf 'contoso\n' > local/denylist.txt

cat > neg.txt <<'EOF'
person@example.com and 12345+octo@users.noreply.github.com
account: "111122223333"
arn:aws:iam::123456789012:role/Example
Windows build 10.0.26100.1 and AssemblyVersion 10.0.0.0
cancellationToken: ct
var token = await client.GetTokenAsync(cancellationToken);
api_key: ""
ATLASSIAN_API_TOKEN=
token: ${{ secrets.GITHUB_TOKEN }}
"https://user:secret@example.atlassian-us-gov-mod.net"
namespace GovCloud.AtlassianMcp
gateway 192.168.1.1
EOF
printf 'aws_access_key_id = %s # public-safe:allow\n' "$key" >> neg.txt

out=$(bash "$scanner" pos.txt neg.txt 2>&1); rc=$?
expect "exits 1 when there are findings" "$([ $rc = 1 ] && echo 0 || echo 1)" "$out"
missing=
for rule in private-key aws-access-key aws-arn-account aws-account-id ec2-instance-id email ssn phone private-ipv4 gov-mil-host jwt secret-assignment denylist; do
  printf '%s\n' "$out" | grep -q "^pos.txt:[0-9]*:$rule:" || missing="$missing $rule"
done
expect "every rule fires on pos.txt" "$([ -z "$missing" ] && echo 0 || echo 1)" "missing:$missing
$out"
expect "nothing fires on neg.txt" "$(printf '%s\n' "$out" | grep -q '^neg.txt:' && echo 1 || echo 0)" "$out"
leaked=
for s in "$key" "$acct" "$atl" "$jwt" jane.doe; do case "$out" in *"$s"*) leaked="$leaked ${s:0:4}..." ;; esac; done
expect "findings are masked" "$([ -z "$leaked" ] && echo 0 || echo 1)" "leaked:$leaked"

out=$(bash "$scanner" neg.txt 2>&1); rc=$?
expect "exits 0 on clean files" "$rc" "$out"

git add neg.txt && git commit -qm clean
cp pos.txt staged.txt && git add staged.txt && printf 'clean\n' > staged.txt
out=$(bash "$scanner" --staged 2>&1); rc=$?
expect "--staged scans the index, not the working tree" "$([ $rc = 1 ] && printf '%s\n' "$out" | grep -q '^staged.txt:2:aws-access-key:' && echo 0 || echo 1)" "$out"

git commit -qm leak && git rm -qf staged.txt && git commit -qm "remove leak"
out=$(bash "$scanner" --history 2>&1); rc=$?
expect "--history finds a secret deleted in a later commit" "$([ $rc = 1 ] && printf '%s\n' "$out" | grep -q '^staged.txt@[0-9a-f]\{8\}:2:aws-access-key:' && echo 0 || echo 1)" "$out"

[ $failed = 0 ] && echo "ALL PASSED" || echo "FAILED"
exit $failed
