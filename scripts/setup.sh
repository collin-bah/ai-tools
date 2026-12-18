#!/usr/bin/env bash
# Sets up ai-tools without admin rights on macOS. Linux works except the aws and
# session-manager-plugin installs. Commands and options match scripts/setup.ps1.
#
#   bash scripts/setup.sh <command> [options]
#
# Commands
#   doctor                       one line per component: ok|missing|needs-config <name> <detail>
#   tools                        install atlassian-mcp, kion, aws, session-manager-plugin into local/
#   env                          create .env with empty Atlassian keys (never overwrites values)
#   mcp-config                   write .cursor/mcp.json for the atlassian server (keeps other servers)
#   path                         add local/bin to PATH in ~/.zprofile and ~/.bash_profile
#   kion-config --url <url>      create ~/.kion.yml if it does not exist
#   aws-profile --name <n> --account <12 digits> --role <role> [--allow-prod]
#   check-atlassian              call <site>/rest/api/3/myself with the .env credentials
#   check-aws --profile <n>      run aws sts get-caller-identity for a profile
#   check-ssm --profile <n> [--instance <id>]  check SSM port forwarding and run-command rights; runs nothing on hosts
#   all                          tools, env, mcp-config, path, then doctor
#
# Options
#   --home <dir>                 use <dir> instead of $HOME for .kion.yml, .aws/config, shell profiles
#   --dry-run                    path: show the change without making it

set -u

REPO=$(cd "$(dirname "$0")/.." && pwd -P)
LOCAL="$REPO/local"
BIN="$LOCAL/bin"
STAGE="$LOCAL/tmp"
LOGS="$LOCAL/logs"
ENV_FILE="$REPO/.env"
MCP_FILE="$REPO/.cursor/mcp.json"
MCP_EXE="$BIN/atlassian-mcp"
KION_EXE="$BIN/kion"
RELEASE="https://github.com/collin-bah/ai-tools/releases/latest/download"
ATLASSIAN_KEYS="ATLASSIAN_SITE_URL ATLASSIAN_ACCOUNT_EMAIL ATLASSIAN_API_TOKEN"
ENV_TEMPLATE_KEYS="$ATLASSIAN_KEYS ATLASSIAN_ALLOW_DELETE"
KION_MODULE="github.com/kionsoftware/kion-cli@v0.18.0"
OS=$(uname -s)

CMD=${1:-help}
[ $# -gt 0 ] && shift
OPT_URL='' OPT_NAME='' OPT_ACCOUNT='' OPT_ROLE='' OPT_PROFILE='' OPT_INSTANCE='' OPT_HOME='' ALLOW_PROD='' DRY_RUN=''
while [ $# -gt 0 ]; do
  case "$1" in
    --allow-prod) ALLOW_PROD=1 ;;
    --dry-run) DRY_RUN=1 ;;
    --url|--name|--account|--role|--profile|--instance|--home)
      [ $# -ge 2 ] || { echo "fail usage $1 needs a value"; exit 2; }
      case "$1" in
        --url) OPT_URL=$2 ;;
        --name) OPT_NAME=$2 ;;
        --account) OPT_ACCOUNT=$2 ;;
        --role) OPT_ROLE=$2 ;;
        --profile) OPT_PROFILE=$2 ;;
        --instance) OPT_INSTANCE=$2 ;;
        --home) OPT_HOME=$2 ;;
      esac
      shift ;;
    *) echo "fail usage unexpected argument: $1"; exit 2 ;;
  esac
  shift
done

USER_HOME=$HOME
if [ -n "$OPT_HOME" ]; then
  USER_HOME=$(cd "$OPT_HOME" 2>/dev/null && pwd -P) || { echo "fail usage --home $OPT_HOME is not a directory"; exit 2; }
fi
KION_YML="$USER_HOME/.kion.yml"
AWS_CONFIG="$USER_HOME/.aws/config"
ZPROFILE="$USER_HOME/.zprofile"
BASH_PROFILE="$USER_HOME/.bash_profile"
# Creating ~/.bash_profile would stop bash from reading an existing ~/.profile.
if [ ! -f "$BASH_PROFILE" ] && { [ -f "$USER_HOME/.profile" ] || [ "$OS" != Darwin ]; }; then
  BASH_PROFILE="$USER_HOME/.profile"
fi
PATH_LINE="export PATH=\"$BIN:\$PATH\" # ai-tools"

# ---------- helpers ----------

result() { STATE=$1; DETAIL=$2; }

rid() {
  case "$OS" in
    Darwin) if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]; then echo osx-arm64; else echo osx-x64; fi ;;
    *) case "$(uname -m)" in aarch64|arm64) echo linux-arm64 ;; *) echo linux-x64 ;; esac ;;
  esac
}

matches() { printf '%s' "$1" | LC_ALL=C grep -Eq "$2"; }

new_stage() { rm -rf "${STAGE:?}/$1" && mkdir -p "$STAGE/$1" && echo "$STAGE/$1"; }

write_file() { mkdir -p "$(dirname "$1")" && cat > "$1.tmp" && mv -f "$1.tmp" "$1"; }

# stdin -> file; prints created | unchanged | updated (backup <path>)
write_if_changed() {
  local f=$1 backup=''
  mkdir -p "$(dirname "$f")"
  cat > "$f.tmp"
  if [ -f "$f" ] && cmp -s "$f" "$f.tmp"; then rm -f "$f.tmp"; echo unchanged; return; fi
  if [ -f "$f" ]; then
    backup="$f.bak-$(date +%Y%m%d%H%M%S)-$$"
    cp -p "$f" "$backup"
    mv -f "$f.tmp" "$f"
    echo "updated (backup $backup)"
    return
  fi
  mv -f "$f.tmp" "$f"
  echo created
}

download() {
  local code=''
  code=$(curl -sSL --retry 2 -o "$2.part" -w '%{http_code}' "$1" 2>/dev/null)
  if [ "$code" = 200 ]; then mv -f "$2.part" "$2"; return 0; fi
  rm -f "$2.part"
  case "$code" in ''|000) DL_ERR="network error" ;; *) DL_ERR="HTTP $code" ;; esac
  return 1
}

find_tool() {
  local c='' out=''
  for c in "$BIN/$1" "$(command -v "$1" 2>/dev/null)"; do
    [ -n "$c" ] && [ -x "$c" ] || continue
    if out=$("$c" --version 2>&1); then
      TOOL_PATH=$c
      TOOL_VERSION=$(printf '%s\n' "$out" | awk 'NR == 1 { print $1 }')
      return 0
    fi
  done
  return 1
}

install_release_zip() {
  local work='' found=''
  work=$(new_stage "$1")
  download "$RELEASE/$1" "$work/$1" || return 1
  unzip -q -o "$work/$1" -d "$work/x" || { DL_ERR="could not unzip $1"; return 1; }
  found=$(find "$work/x" -type f -name "$2" | head -n 1)
  [ -n "$found" ] || { DL_ERR="$1 has no $2 inside"; return 1; }
  mkdir -p "$BIN" && mv -f "$found" "$BIN/$2" && chmod +x "$BIN/$2" && rm -rf "$work"
}

env_value() {
  [ -f "$ENV_FILE" ] || return 0
  awk -v k="$1" -v q="'" '
    { sub(/\r$/, "") }
    $0 ~ ("^[ \t]*" k "[ \t]*=") { v = $0; sub(/^[^=]*=/, "", v); gsub(/^[ \t]+|[ \t]+$/, "", v); gsub("^[\"" q "]|[\"" q "]$", "", v); val = v }
    END { printf "%s", val }' "$ENV_FILE"
}

env_has_key() { [ -f "$ENV_FILE" ] && grep -Eq "^[[:space:]]*$1[[:space:]]*=" "$ENV_FILE"; }

ends_without_newline() { [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ]; }

# One JSON routine for .cursor/mcp.json, run by macOS's built-in JavaScript (osascript) or node.
JSON_JS='function main(a) {
  var want = { command: a[2], args: ["--stdio", "--env-file", a[3]] };
  var j = a[1] ? JSON.parse(a[1]) : {};
  if (a[0] === "merge") {
    if (j === null || typeof j !== "object" || Array.isArray(j)) throw new Error("top level is not an object");
    if (!j.mcpServers || typeof j.mcpServers !== "object") j.mcpServers = {};
    j.mcpServers.atlassian = want;
    return JSON.stringify(j, null, 2);
  }
  var s = j && j.mcpServers && j.mcpServers.atlassian;
  if (!s) return "missing";
  return s.command === want.command && JSON.stringify(s.args) === JSON.stringify(want.args) ? "ok" : "needs-config " + s.command;
}'

run_json() {
  if [ "$OS" = Darwin ]; then
    osascript -l JavaScript -e "$JSON_JS" -e 'function run(argv) { return main(argv) }' "$@" 2>/dev/null
  elif command -v node >/dev/null 2>&1; then
    node -e "$JSON_JS; process.stdout.write(main(process.argv.slice(1)) + '\n')" "$@" 2>/dev/null
  else
    return 127
  fi
}

# ~/.kion.yml has a top-level `favorites:` list. Update the named item in place or append one.
read -r -d '' KION_AWK <<'AWK' || true
function q(s) { return "\"" s "\"" }
function block(ind) { return ind "- name: " q(name) "\n" ind "  account: " q(acct) "\n" ind "  cloud_access_role: " q(role) }
{ sub(/\r$/, ""); L[++n] = $0 }
END {
  start = 0
  for (i = 1; i <= n; i++) if (L[i] ~ /^favorites:[ \t]*(\[[ \t]*\])?[ \t]*(#.*)?$/) { start = i; break }
  if (!start) { for (i = 1; i <= n; i++) print L[i]; print "favorites:"; print block("  "); exit }
  if (L[start] ~ /\[/) {
    for (i = 1; i <= n; i++) if (i == start) { print "favorites:"; print block("  ") } else print L[i]
    exit
  }
  last = start
  for (e = start + 1; e <= n && (L[e] == "" || L[e] ~ /^[ \t#-]/); e++) if (L[e] !~ /^[ \t]*(#.*)?$/) last = e
  ni = 0
  for (i = start + 1; i <= last; i++) if (L[i] ~ /^[ \t]*-[ \t]/) { ni++; FROM[ni] = i; match(L[i], /^[ \t]*/); IND[ni] = substr(L[i], 1, RLENGTH) }
  at = last
  add = block(ni ? IND[1] : "  ")
  for (k = 1; k <= ni; k++) {
    to = (k < ni) ? FROM[k + 1] - 1 : last
    hit = 0
    for (i = FROM[k]; i <= to; i++) if (L[i] ~ /^[ \t]*-?[ \t]*name:/) {
      v = L[i]; sub(/^[ \t]*-?[ \t]*name:[ \t]*/, "", v); sub(/[ \t]*#.*$/, "", v); gsub(/^["']|["']$/, "", v)
      if (v == name) hit = 1
    }
    if (!hit) continue
    seenA = 0; seenR = 0
    for (i = FROM[k]; i <= to; i++) {
      if (match(L[i], /^[ \t]*-?[ \t]*account:/)) { L[i] = substr(L[i], 1, RLENGTH) " " q(acct); seenA = 1 }
      else if (match(L[i], /^[ \t]*-?[ \t]*cloud_access_role:/)) { L[i] = substr(L[i], 1, RLENGTH) " " q(role); seenR = 1 }
    }
    at = to; add = ""
    if (!seenA) add = IND[k] "  account: " q(acct)
    if (!seenR) add = add (add != "" ? "\n" : "") IND[k] "  cloud_access_role: " q(role)
    break
  }
  for (i = 1; i <= n; i++) { print L[i]; if (i == at && add != "") print add }
}
AWK

# ~/.aws/config is INI. Update keys inside [profile <name>] in place or append the section.
read -r -d '' AWS_AWK <<'AWK' || true
{ sub(/\r$/, ""); L[++n] = $0 }
END {
  s = 0
  for (i = 1; i <= n; i++) { t = L[i]; gsub(/[ \t]/, "", t); if (t == "[profile" name "]") { s = i; break } }
  if (!s) {
    for (i = 1; i <= n; i++) print L[i]
    if (n && L[n] != "") print ""
    print "[profile " name "]"; print "credential_process = " cp; print "region = " region
    exit
  }
  last = s; seenC = 0; seenR = 0
  for (i = s + 1; i <= n && L[i] !~ /^[ \t]*\[/; i++) {
    if (L[i] !~ /^[ \t]*([#;].*)?$/) last = i
    if (L[i] ~ /^[ \t]*credential_process[ \t]*=/) { L[i] = "credential_process = " cp; seenC = 1 }
    else if (L[i] ~ /^[ \t]*region[ \t]*=/) { L[i] = "region = " region; seenR = 1 }
  }
  add = ""
  if (!seenC) add = "credential_process = " cp
  if (!seenR) add = add (add != "" ? "\n" : "") "region = " region
  for (i = 1; i <= n; i++) { print L[i]; if (i == last && add != "") print add }
}
AWK

# ---------- step registry: doctor, tools, all, and the single-step commands iterate this ----------
# Each step <name> has check_<name> (sets STATE and DETAIL) and, if installable, install_<name>
# (prints a one-line message last, returns non-zero on failure). Dashes in names become underscores.

STEPS="atlassian-mcp env mcp-config path aws session-manager-plugin kion kion-config aws-profiles"
TOOL_STEPS="atlassian-mcp kion aws session-manager-plugin"

check_atlassian_mcp() { if [ -x "$MCP_EXE" ]; then result ok "$MCP_EXE"; else result missing "$MCP_EXE not found"; fi; }
install_atlassian_mcp() {
  local r='' asset='' why='' out='' log='' src="$REPO/servers/atlassian-mcp"
  r=$(rid)
  asset="atlassian-mcp-$r.zip"
  if install_release_zip "$asset" atlassian-mcp; then echo "downloaded $asset"; return 0; fi
  why="release download failed ($DL_ERR)"
  if ! command -v dotnet >/dev/null 2>&1 || ! (cd "$src" && dotnet --version >/dev/null 2>&1); then
    echo "$why and no .NET 10 SDK to build it; ask a maintainer to publish a release"; return 1
  fi
  out=$(new_stage atlassian-mcp-publish)
  mkdir -p "$LOGS"
  log="$LOGS/atlassian-mcp-publish.log"
  if ! (cd "$src" && dotnet publish src/GovCloud.AtlassianMcp -c Release -r "$r" --self-contained \
        -p:PublishSingleFile=true -p:AssemblyName=atlassian-mcp -o "$out") >"$log" 2>&1; then
    echo "$why and dotnet publish failed (log $log)"; return 1
  fi
  mkdir -p "$BIN" && mv -f "$out/atlassian-mcp" "$MCP_EXE" && chmod +x "$MCP_EXE" && rm -rf "$out"
  echo "built from source with dotnet; $why"
}

check_env() {
  local k='' empty=''
  [ -f "$ENV_FILE" ] || { result missing "$ENV_FILE not found"; return; }
  for k in $ATLASSIAN_KEYS; do [ -n "$(env_value "$k")" ] || empty="$empty $k"; done
  if [ -n "$empty" ]; then result needs-config "$ENV_FILE fill in:$empty"; else result ok "$ENV_FILE"; fi
}
install_env() {
  local k='' add='' how=created
  [ -f "$ENV_FILE" ] && how="added empty keys to"
  for k in $ENV_TEMPLATE_KEYS; do env_has_key "$k" || add="$add $k"; done
  [ -n "$add" ] || { echo "kept $ENV_FILE"; return 0; }
  {
    [ -f "$ENV_FILE" ] && cat "$ENV_FILE"
    ends_without_newline "$ENV_FILE" && echo
    for k in $add; do echo "$k="; done
  } | write_file "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  echo "$how $ENV_FILE"
}

check_mcp_config() {
  local s='' rc=0
  [ -f "$MCP_FILE" ] || { result missing "$MCP_FILE not found"; return; }
  s=$(run_json status "$(cat "$MCP_FILE")" "$MCP_EXE" "$ENV_FILE") || rc=$?
  case "$rc" in
    0) ;;
    127) result needs-config "cannot read $MCP_FILE without osascript or node"; return ;;
    *) result needs-config "$MCP_FILE is not valid JSON"; return ;;
  esac
  case "$s" in
    ok) result ok "atlassian -> $MCP_EXE" ;;
    missing) result missing "no atlassian server in $MCP_FILE" ;;
    *) result needs-config "atlassian points at ${s#needs-config }" ;;
  esac
}
install_mcp_config() {
  local text='' out=''
  [ -f "$MCP_FILE" ] && text=$(cat "$MCP_FILE")
  out=$(run_json merge "$text" "$MCP_EXE" "$ENV_FILE") || {
    echo "$MCP_FILE is not valid JSON (or neither osascript nor node is available); fix or delete it, then rerun"; return 1
  }
  echo "$(printf '%s\n' "$out" | write_if_changed "$MCP_FILE") $MCP_FILE"
}

check_path() {
  local f='' missing=''
  for f in "$ZPROFILE" "$BASH_PROFILE"; do grep -qxF "$PATH_LINE" "$f" 2>/dev/null || missing="$missing $f"; done
  if [ -z "$missing" ]; then result ok "$BIN on PATH in $ZPROFILE $BASH_PROFILE"; else result missing "$BIN not on PATH in$missing"; fi
}
install_path() {
  local f='' files=''
  for f in "$ZPROFILE" "$BASH_PROFILE"; do
    grep -qxF "$PATH_LINE" "$f" 2>/dev/null && continue
    files="$files $f"
    [ -n "$DRY_RUN" ] && continue
    { ends_without_newline "$f" && echo; echo "$PATH_LINE"; } >> "$f"
  done
  if [ -n "$DRY_RUN" ]; then echo "dry run: would append the PATH line to$files"; return 0; fi
  echo "added $BIN to PATH in$files; restart Grok Build to pick it up"
}

check_aws() { if find_tool aws; then result ok "$TOOL_PATH $TOOL_VERSION"; else result missing "aws cli not found"; fi; }
install_aws() {
  local work='' loc='' log="$LOGS/awscli-installer.log"
  [ "$OS" = Darwin ] || { echo "automatic install is macOS-only; see https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"; return 1; }
  work=$(new_stage awscli)
  download https://awscli.amazonaws.com/AWSCLIV2.pkg "$work/AWSCLIV2.pkg" || { echo "AWSCLIV2.pkg download failed ($DL_ERR)"; return 1; }
  loc=$(printf '%s' "$LOCAL" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')
  cat > "$work/choices.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <array>
    <dict>
      <key>choiceAttribute</key>
      <string>customLocation</string>
      <key>attributeSetting</key>
      <string>$loc</string>
      <key>choiceIdentifier</key>
      <string>default</string>
    </dict>
  </array>
</plist>
EOF
  mkdir -p "$LOGS"
  installer -pkg "$work/AWSCLIV2.pkg" -target CurrentUserHomeDirectory -applyChoiceChangesXML "$work/choices.xml" >"$log" 2>&1 \
    || { echo "installer failed (log $log)"; return 1; }
  [ -x "$LOCAL/aws-cli/aws" ] || { echo "aws missing after install (log $log)"; return 1; }
  mkdir -p "$BIN" && ln -sf "$LOCAL/aws-cli/aws" "$BIN/aws" && rm -rf "$work"
  echo "installed to $LOCAL/aws-cli"
}

check_session_manager_plugin() {
  if find_tool session-manager-plugin; then result ok "$TOOL_PATH $TOOL_VERSION"; else result missing "session-manager-plugin not found"; fi
}
install_session_manager_plugin() {
  local work='' arch=mac target="$LOCAL/sessionmanagerplugin"
  [ "$OS" = Darwin ] || { echo "automatic install is macOS-only; see https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html"; return 1; }
  [ "$(rid)" = osx-arm64 ] && arch=mac_arm64
  work=$(new_stage session-manager-plugin)
  download "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/$arch/sessionmanager-bundle.zip" "$work/bundle.zip" \
    || { echo "sessionmanager-bundle.zip download failed ($DL_ERR)"; return 1; }
  unzip -q -o "$work/bundle.zip" -d "$work" || { echo "could not unzip sessionmanager-bundle.zip"; return 1; }
  # The bundle's own `install` script needs python3, which a fresh Mac may not have; it only copies files.
  rm -rf "$target" && mkdir -p "$target" && cp -R "$work/sessionmanager-bundle/." "$target/" || { echo "could not copy plugin files"; return 1; }
  chmod +x "$target/bin/session-manager-plugin"
  mkdir -p "$BIN" && ln -sf "$target/bin/session-manager-plugin" "$BIN/session-manager-plugin" && rm -rf "$work"
  echo "installed to $target"
}

check_kion() { if [ -x "$KION_EXE" ]; then result ok "$KION_EXE"; else result missing "$KION_EXE not found"; fi; }
install_kion() {
  local asset='' why='' gobin='' log="$LOGS/kion-go-install.log"
  asset="kion-$(rid).zip"
  if install_release_zip "$asset" kion; then echo "downloaded $asset"; return 0; fi
  why="release download failed ($DL_ERR)"
  command -v go >/dev/null 2>&1 || { echo "$why and no Go toolchain to build it; ask a maintainer to publish a release"; return 1; }
  gobin=$(new_stage kion-gobin)
  mkdir -p "$LOGS"
  GOBIN="$gobin" go install "$KION_MODULE" >"$log" 2>&1 || { echo "$why and go install failed (log $log)"; return 1; }
  mkdir -p "$BIN" && mv -f "$gobin/kion-cli" "$KION_EXE" && rm -rf "$gobin"
  echo "built with go install $KION_MODULE; $why"
}

check_kion_config() {
  local k='' empty=''
  [ -f "$KION_YML" ] || { result missing "$KION_YML not found"; return; }
  for k in url api_key; do grep -Eq "^[[:space:]]+$k:[[:space:]]*[\"']?[^[:space:]\"'#]" "$KION_YML" || empty="$empty $k"; done
  if [ -n "$empty" ]; then result needs-config "$KION_YML fill in:$empty"; else result ok "$KION_YML"; fi
}
install_kion_config() {
  [ -f "$KION_YML" ] && { echo "kept $KION_YML"; return 0; }
  matches "$OPT_URL" '^https?://[^[:space:]/]+[^[:space:]]*$' || { echo "needs --url https://<your kion host>"; return 1; }
  printf 'kion:\n  url: %s\n  api_key: ""\n  default_region: us-east-1\nfavorites: []\n' "$OPT_URL" | write_file "$KION_YML"
  chmod 600 "$KION_YML"
  echo "created $KION_YML"
}

check_aws_profiles() {
  local names=''
  [ -f "$AWS_CONFIG" ] && names=$(awk '
    { sub(/\r$/, "") }
    /^[ \t]*\[/ { s = $0; sub(/^[ \t]*\[[ \t]*/, "", s); sub(/^profile[ \t]+/, "", s); sub(/[ \t]*\].*$/, "", s); next }
    s != "" && /^[ \t]*credential_process[ \t]*=.*kion/ { printf "%s%s", (n++ ? "," : ""), s }' "$AWS_CONFIG")
  if [ -n "$names" ]; then result ok "$names"; else result missing "no profiles in $AWS_CONFIG use kion"; fi
}

FAILURES=0
step_fn() { printf '%s' "$1" | tr - _; }
run_check() { STATE=fail; DETAIL="no check"; "check_$(step_fn "$1")"; }
doctor() { local s=; for s in $STEPS; do run_check "$s"; echo "$STATE $s $DETAIL"; done; }
run_steps() {
  local s='' msg=''
  for s in "$@"; do
    run_check "$s"
    if [ "$STATE" = ok ]; then echo "ok $s $DETAIL (already done)"; continue; fi
    if msg=$("install_$(step_fn "$s")" 2>&1); then
      run_check "$s"
      echo "$STATE $s $(printf '%s\n' "$msg" | tail -n 1); $DETAIL"
    else
      FAILURES=$((FAILURES + 1))
      echo "fail $s $(printf '%s\n' "$msg" | tail -n 1)"
    fi
  done
}

# ---------- commands that take arguments ----------

cmd_aws_profile() {
  local lc='' kion='' aws='' cp=''
  matches "$OPT_NAME" '^[A-Za-z0-9][A-Za-z0-9._-]*$' || { echo "fail aws-profile --name must be letters, digits, dot, dash or underscore"; return 2; }
  matches "$OPT_ACCOUNT" '^[0-9]{12}$' || { echo "fail aws-profile --account must be 12 digits"; return 2; }
  matches "$OPT_ROLE" '^[A-Za-z0-9][A-Za-z0-9 ._+=,@-]*$' || { echo "fail aws-profile --role is required (letters, digits, spaces, ._+=,@-)"; return 2; }
  lc=$(printf '%s %s' "$OPT_NAME" "$OPT_ROLE" | tr '[:upper:]' '[:lower:]')
  case "$lc" in
    *prod*) [ -n "$ALLOW_PROD" ] || { echo "fail aws-profile refusing '$OPT_NAME': the name or role contains 'prod'; rerun with --allow-prod only if you are sure"; return 1; } ;;
  esac
  [ -f "$KION_YML" ] || { echo "fail aws-profile $KION_YML not found; run kion-config --url <url> first"; return 1; }
  kion=$(awk -v name="$OPT_NAME" -v acct="$OPT_ACCOUNT" -v role="$OPT_ROLE" "$KION_AWK" "$KION_YML" | write_if_changed "$KION_YML")
  cp="\"$KION_EXE\" favorite --credential-process $OPT_NAME"
  aws=$({ [ -f "$AWS_CONFIG" ] && cat "$AWS_CONFIG"; } | awk -v name="$OPT_NAME" -v cp="$cp" -v region=us-east-1 "$AWS_AWK" | write_if_changed "$AWS_CONFIG")
  echo "ok aws-profile $OPT_NAME kion favorite $kion in $KION_YML; aws profile $aws in $AWS_CONFIG"
}

curl_quote() { printf '%s' "$1" | sed 's/[\\"]/\\&/g'; }

cmd_check_atlassian() {
  local k='' empty='' site='' code='' name='' body="$STAGE/myself.json"
  [ -f "$ENV_FILE" ] || { echo "fail no .env at $ENV_FILE; run the env command first"; return 1; }
  for k in $ATLASSIAN_KEYS; do [ -n "$(env_value "$k")" ] || empty="$empty $k"; done
  [ -z "$empty" ] || { echo "fail .env is missing values for:$empty"; return 1; }
  site=$(env_value ATLASSIAN_SITE_URL)
  mkdir -p "$STAGE"
  code=$(printf 'user = "%s:%s"\n' "$(curl_quote "$(env_value ATLASSIAN_ACCOUNT_EMAIL)")" "$(curl_quote "$(env_value ATLASSIAN_API_TOKEN)")" \
    | curl -sS -K - -o "$body" -w '%{http_code}' --max-time 30 -H 'Accept: application/json' "${site%/}/rest/api/3/myself" 2>/dev/null)
  name=$(sed -n 's/.*"displayName"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$body" 2>/dev/null | head -n 1)
  rm -f "$body"
  case "$code" in
    200) [ -n "$name" ] && { echo "ok $name"; return 0; }
         echo "fail unexpected response (is ATLASSIAN_SITE_URL your https://<site>.atlassian.net address?)"; return 1 ;;
    ''|000) echo "fail network error reaching ${site%/}"; return 1 ;;
    *) echo "fail HTTP $code"; return 1 ;;
  esac
}

cmd_check_aws() {
  local out='' rc=0
  [ -n "$OPT_PROFILE" ] || { echo "fail check-aws needs --profile <name>"; return 2; }
  find_tool aws || { echo "fail aws cli not found; run the tools command first"; return 1; }
  out=$("$TOOL_PATH" sts get-caller-identity --profile "$OPT_PROFILE" --query Arn --output text 2>&1) || rc=$?
  out=$(printf '%s' "$out" | mask)
  if [ "$rc" -eq 0 ]; then echo "ok $out"; return 0; fi
  echo "fail $out"
  return 1
}

mask() { tr '\r\n' '  ' | sed -e 's/[0-9]\{12\}/************/g' -e 's/  */ /g' -e 's/^ //' -e 's/ $//'; }

aws_reason() {
  local text=''
  text=$(printf '%s' "$1" | mask)
  case "$text" in
    '') echo "no output from aws" ;;
    *AccessDenied*|*UnauthorizedOperation*|*"not authorized"*) echo AccessDenied ;;
    *"An error occurred ("*")"*) text=${text#*"An error occurred ("}; echo "${text%%)*}" ;;
    *) printf '%s\n' "$text" | cut -c 1-120 ;;
  esac
}

SSM_FAILED=0
report() { [ "$1" = ok ] || SSM_FAILED=1; echo "$*"; }

# The session runs in its own process group (set -m) so one kill reaches session-manager-plugin too.
# Git Bash runs native aws.exe -> session-manager-plugin.exe, which only taskkill /T reaches.
kill_session() {
  [ -r "/proc/$1/winpid" ] && taskkill //PID "$(cat "/proc/$1/winpid")" //T //F >/dev/null 2>&1
  kill -TERM -- "-$1" 2>/dev/null
  wait "$1" 2>/dev/null
  return 0
}

# Runs from the EXIT trap too, so Ctrl-C or an error mid-check still ends the session.
PF_DIR='' PF_PID=''
port_forward_cleanup() {
  local id=''
  [ -n "$PF_DIR" ] || return 0
  id=$(sed -n 's/.*SessionId: \([^[:space:]]*\).*/\1/p' "$PF_DIR/out" "$PF_DIR/err" 2>/dev/null | head -n 1)
  [ -z "$id" ] || "$TOOL_PATH" ssm terminate-session --session-id "$id" --profile "$OPT_PROFILE" >/dev/null 2>&1
  [ -z "$PF_PID" ] || kill_session "$PF_PID"
  rm -rf "$PF_DIR"
  PF_DIR='' PF_PID=''
}

port_forward() {
  local deadline=$((SECONDS + 20))
  PF_DIR=$(new_stage check-ssm)
  set -m
  "$TOOL_PATH" ssm start-session --profile "$OPT_PROFILE" --target "$1" --document-name AWS-StartPortForwardingSession \
    --parameters portNumber=80,localPortNumber=0 >"$PF_DIR/out" 2>"$PF_DIR/err" </dev/null &
  PF_PID=$!
  set +m
  while :; do
    if grep -qE 'Waiting for connections|opened for sessionId' "$PF_DIR/out" "$PF_DIR/err" 2>/dev/null; then report ok port-forward "$2"; break; fi
    if ! kill -0 "$PF_PID" 2>/dev/null; then report fail port-forward "$(aws_reason "$(cat "$PF_DIR/out" "$PF_DIR/err")")"; break; fi
    if [ "$SECONDS" -ge "$deadline" ]; then report fail port-forward "no session after 20s"; break; fi
    sleep 0.25
  done
  port_forward_cleanup
}

# AWS-RunShellScript requires `commands`, so an authorized caller gets InvalidParameters and nothing is queued.
read_commands() {
  local out='' why=''
  if out=$("$TOOL_PATH" ssm send-command --instance-ids "$1" --document-name AWS-RunShellScript --parameters '{}' \
      --query Command.CommandId --output text --profile "$OPT_PROFILE" 2>&1); then
    out=$(printf '%s' "$out" | tr -d '\r\n ')
    "$TOOL_PATH" ssm cancel-command --command-id "$out" --profile "$OPT_PROFILE" >/dev/null 2>&1
    report fail read-commands "probe unexpectedly accepted; cancelled $out"
    return
  fi
  why=$(aws_reason "$out")
  case "$why" in
    InvalidParameters|ValidationException) report ok read-commands ;;
    *) report fail read-commands "$why" ;;
  esac
}

cmd_check_ssm() {
  local list='' id='' ping='' name='' label=''
  [ -n "$OPT_PROFILE" ] || { echo "fail check-ssm needs --profile <name>"; return 2; }
  find_tool aws || { echo "fail aws cli not found; run the tools command first"; return 1; }
  PATH="$BIN:$PATH"
  export PATH
  list=$("$TOOL_PATH" ssm describe-instance-information --query 'InstanceInformationList[].[InstanceId,PingStatus]' --output text \
    --profile "$OPT_PROFILE" 2>&1) || { echo "fail ssm-visible $(aws_reason "$list")"; return 1; }
  list=$(printf '%s\n' "$list" | tr -d '\r' | awk 'NF')
  [ -n "$list" ] || { echo "fail ssm-visible no SSM-managed instances in this account"; return 1; }
  echo "ok ssm-visible $(printf '%s\n' "$list" | wc -l | tr -d ' ') instances"

  if [ -n "$OPT_INSTANCE" ]; then
    id=$OPT_INSTANCE
    ping=$(printf '%s\n' "$list" | awk -v id="$id" '$1 == id { print $2; exit }')
    [ -n "$ping" ] || { echo "fail target $id is not SSM-managed in this account"; return 1; }
    [ "$ping" = Online ] || { echo "fail target $id is $ping"; return 1; }
  else
    id=$(printf '%s\n' "$list" | awk '$2 == "Online" { print $1; exit }')
    [ -n "$id" ] || { echo "fail target no SSM-managed instance is Online"; return 1; }
  fi
  name=$("$TOOL_PATH" ec2 describe-instances --instance-ids "$id" --query "Reservations[0].Instances[0].Tags[?Key=='Name'].Value" \
    --output text --profile "$OPT_PROFILE" 2>/dev/null | mask)
  case "$name" in ''|None) label=$id ;; *) label=$name ;; esac

  trap port_forward_cleanup EXIT
  trap 'exit 130' INT TERM
  port_forward "$id" "$label"
  read_commands "$id"
  return "$SSM_FAILED"
}

# ---------- dispatch ----------

case "$CMD" in
  doctor) doctor; exit 0 ;;
  tools) run_steps $TOOL_STEPS ;;
  env|mcp-config|path|kion-config) run_steps "$CMD" ;;
  aws-profile) cmd_aws_profile; exit $? ;;
  check-atlassian) cmd_check_atlassian; exit $? ;;
  check-aws) cmd_check_aws; exit $? ;;
  check-ssm) cmd_check_ssm; exit $? ;;
  all) run_steps $TOOL_STEPS env mcp-config path; doctor ;;
  help|-h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
  *) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
[ "$FAILURES" -eq 0 ]
