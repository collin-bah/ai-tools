# Exercises scripts/setup.ps1 against a throwaway repo and home folder.
#   powershell -ExecutionPolicy Bypass -File scripts/tests/test-setup.ps1 [-Shell powershell|pwsh]
# Never touches your real ~/.kion.yml, ~/.aws/config, user PATH, .env, or .cursor/mcp.json.
param([string]$Shell = 'powershell')
$ErrorActionPreference = 'Stop'

$scripts = Split-Path $PSScriptRoot -Parent
$root = Join-Path ([IO.Path]::GetTempPath()) ('ai-tools-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$repo = Join-Path $root 'repo'
$fakeHome = Join-Path $root 'home'
New-Item -ItemType Directory -Force (Join-Path $repo 'scripts'), (Join-Path $repo 'local\bin'), (Join-Path $repo '.cursor'), $fakeHome | Out-Null
Copy-Item (Join-Path $scripts 'setup.ps1') (Join-Path $repo 'scripts')
$realKion = Join-Path (Split-Path $scripts -Parent) 'local\bin\kion.exe'
if (Test-Path $realKion) { Copy-Item $realKion (Join-Path $repo 'local\bin') }

$envFile = Join-Path $repo '.env'
$mcpFile = Join-Path $repo '.cursor\mcp.json'
$kionYml = Join-Path $fakeHome '.kion.yml'
$awsConfig = Join-Path $fakeHome '.aws\config'
$Script:Failed = 0

function Run([string[]]$CmdArgs) {
    $ErrorActionPreference = 'Continue'
    $out = & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'scripts\setup.ps1') @CmdArgs --home $fakeHome 2>&1 | ForEach-Object { "$_" }
    [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
}
function Expect([string]$What, [bool]$Cond, [string]$Detail = '') {
    if ($Cond) { Write-Output "PASS $What" } else { $Script:Failed++; Write-Output "FAIL $What :: $Detail" }
}
function Text([string]$Path) { if (Test-Path $Path) { (Get-Content -Raw $Path) -replace "`r`n", "`n" } else { '' } }
function Json([string]$Path) { node -e "process.stdout.write(JSON.stringify(JSON.parse(require('fs').readFileSync(process.argv[1],'utf8'))))" $Path | ConvertFrom-Json }

$r = Run 'env'
Expect 'env creates .env with empty keys' ($r.Code -eq 0 -and $r.Out -match '^needs-config env created' -and (Text $envFile) -ceq "ATLASSIAN_SITE_URL=`nATLASSIAN_ACCOUNT_EMAIL=`nATLASSIAN_API_TOKEN=`nATLASSIAN_ALLOW_DELETE=`n") $r.Out

$token = 'tok' + 'en-value-0123456789'
"ATLASSIAN_SITE_URL=https://site.example.com`nATLASSIAN_ACCOUNT_EMAIL=me@example.com`nATLASSIAN_API_TOKEN=$token`n" | Set-Content -NoNewline $envFile
$r = Run 'env'
Expect 'env keeps existing values' ($r.Out -match '^ok env' -and (Text $envFile).Contains($token)) $r.Out
$r = Run 'doctor'
Expect 'doctor exits 0 and never prints secrets' ($r.Code -eq 0 -and -not $r.Out.Contains($token) -and -not $r.Out.Contains('me@example.com') -and @($r.Out -split "`n").Count -eq 9) $r.Out

'{"mcpServers":{"other":{"command":"x","args":["--one"],"env":{"K":"V"}}}}' | Set-Content -NoNewline $mcpFile
$r = Run 'mcp-config'
$j = Json $mcpFile
$bytes = [IO.File]::ReadAllBytes($mcpFile)
$wantCmd = (Join-Path $repo 'local\bin\atlassian-mcp.exe') -replace '\\', '/'
Expect 'mcp-config merges and keeps other servers' ($r.Code -eq 0 -and $j.mcpServers.other.command -eq 'x' -and @($j.mcpServers.other.args).Count -eq 1 -and $j.mcpServers.other.env.K -eq 'V') $r.Out
Expect 'mcp-config writes absolute forward-slash paths' ($j.mcpServers.atlassian.command -eq $wantCmd -and (@($j.mcpServers.atlassian.args) -join ' ') -eq "--stdio --env-file $($envFile -replace '\\', '/')") (Text $mcpFile)
Expect 'mcp-config writes no BOM' ($bytes[0] -ne 0xEF)
$r = Run 'mcp-config'
Expect 'mcp-config rerun is a no-op' ($r.Out -match '^ok mcp-config .*already done') $r.Out
'{ not json' | Set-Content -NoNewline $mcpFile
$r = Run 'mcp-config'
Expect 'mcp-config refuses invalid JSON and leaves it alone' ($r.Code -eq 1 -and $r.Out -match '^fail mcp-config' -and (Text $mcpFile) -eq '{ not json') $r.Out
Remove-Item $mcpFile

$before = [Environment]::GetEnvironmentVariable('Path', 'User')
$r = Run 'path', '--dry-run'
Expect 'path --dry-run reports and changes nothing' ($r.Out -match 'dry run' -and [Environment]::GetEnvironmentVariable('Path', 'User') -ceq $before) $r.Out

$r = Run 'kion-config'
Expect 'kion-config without --url fails' ($r.Code -eq 1 -and -not (Test-Path $kionYml)) $r.Out
$r = Run 'kion-config', '--url', 'https://kion.example.com'
Expect 'kion-config creates skeleton' ($r.Code -eq 0 -and (Text $kionYml) -ceq "kion:`n  url: https://kion.example.com`n  api_key: `"`"`n  default_region: us-east-1`nfavorites: []`n") (Text $kionYml)
$r = Run 'kion-config', '--url', 'https://other.example.com'
Expect 'kion-config never overwrites' ($r.Code -eq 0 -and $r.Out -match 'kept' -and (Text $kionYml).Contains('kion.example.com') -and -not (Text $kionYml).Contains('other.example.com')) $r.Out

$r = Run 'aws-profile', '--name', 'team-prod', '--account', '111122223333', '--role', 'Dev'
$r2 = Run 'aws-profile', '--name', 'team', '--account', '111122223333', '--role', 'PRODAdmin'
Expect 'aws-profile refuses prod in name or role' ($r.Code -eq 1 -and $r2.Code -eq 1 -and $r.Out -match 'refusing' -and -not (Test-Path $awsConfig)) "$($r.Out) | $($r2.Out)"
$r = Run 'aws-profile', '--name', 'bad', '--account', '123', '--role', 'Dev'
Expect 'aws-profile rejects a bad account id' ($r.Code -eq 2) $r.Out

$r = Run 'aws-profile', '--name', 'sandbox', '--account', '111122223333', '--role', 'Read Only'
$k = Text $kionYml
$a = Text $awsConfig
$kionPath = (Join-Path $repo 'local\bin\kion.exe') -replace '\\', '/'
Expect 'aws-profile writes kion favorite' ($r.Code -eq 0 -and $k.Contains("favorites:`n  - name: `"sandbox`"`n    account: `"111122223333`"`n    cloud_access_role: `"Read Only`"`n") -and -not $k.Contains('[]')) $k
Expect 'aws-profile writes aws profile' ($a -ceq "[profile sandbox]`ncredential_process = `"$kionPath`" favorite --credential-process sandbox`nregion = us-east-1`n") $a
function Backups { @(Get-ChildItem $fakeHome -Recurse -Filter '*.bak-*').Count }
$n = Backups
$r = Run 'aws-profile', '--name', 'sandbox', '--account', '111122223333', '--role', 'Read Only'
Expect 'aws-profile rerun is unchanged and makes no backups' ($r.Out -match 'favorite unchanged.*profile unchanged' -and (Backups) -eq $n) $r.Out

$r = Run 'aws-profile', '--name', 'x-prod', '--account', '444455556666', '--role', 'Admin', '--allow-prod'
Expect '--allow-prod permits prod and appends a second favorite' ($r.Code -eq 0 -and (Text $kionYml) -match '(?s)name: "sandbox".*name: "x-prod"' -and (Text $awsConfig) -match '(?s)\[profile sandbox\].*\n\n\[profile x-prod\]') (Text $kionYml)

(Text $kionYml).Replace("cloud_access_role: `"Read Only`"`n", "cloud_access_role: `"Read Only`"`n    region: us-gov-west-1 # keep me`n") | Set-Content -NoNewline $kionYml
(Text $awsConfig).Replace("region = us-east-1`n`n[profile x-prod]", "region = us-east-1`noutput = json`n`n[profile x-prod]") | Set-Content -NoNewline $awsConfig
$n = Backups
$r = Run 'aws-profile', '--name', 'sandbox', '--account', '777788889999', '--role', 'Dev'
$k = Text $kionYml
$a = Text $awsConfig
Expect 'aws-profile updates in place and keeps extra fields' ($k.Contains("  - name: `"sandbox`"`n    account: `"777788889999`"`n    cloud_access_role: `"Dev`"`n    region: us-gov-west-1 # keep me`n") -and ([regex]::Matches($k, 'name: "sandbox"').Count -eq 1) -and $a.Contains("output = json")) $k
Expect 'aws-profile backs up only the file it changed' ((Backups) -eq $n + 1 -and @(Get-ChildItem $fakeHome -Filter '.kion.yml.bak-*').Count -ge 1) "$n -> $(Backups)"

$r = Run 'doctor'
Expect 'doctor sees kion config and profiles' ($r.Out -match '(?m)^needs-config kion-config .*api_key' -and $r.Out -match '(?m)^ok aws-profiles sandbox,x-prod$') $r.Out

if (Test-Path (Join-Path $repo 'local\bin\kion.exe')) {
    $saved = @{ AWS_CONFIG_FILE = $env:AWS_CONFIG_FILE; AWS_SHARED_CREDENTIALS_FILE = $env:AWS_SHARED_CREDENTIALS_FILE; USERPROFILE = $env:USERPROFILE; HOME = $env:HOME }
    $env:AWS_CONFIG_FILE = $awsConfig
    $env:AWS_SHARED_CREDENTIALS_FILE = Join-Path $fakeHome '.aws\credentials'
    $env:USERPROFILE = $fakeHome
    $env:HOME = $fakeHome
    try { $r = Run 'check-aws', '--profile', 'sandbox' } finally { foreach ($k in $saved.Keys) { Set-Item "env:$k" $saved[$k] } }
    Expect 'check-aws runs kion through credential_process and fails cleanly' ($r.Code -eq 1 -and $r.Out -match '^fail aws: .*custom-process' -and $r.Out -notmatch 'RemoteException|\d{12}') $r.Out
    Write-Output "     check-aws said: $($r.Out)"
}

$r = Run 'check-atlassian'
Expect 'check-atlassian reports a reason without secrets' ($r.Code -eq 1 -and $r.Out -match '^fail ' -and -not $r.Out.Contains($token)) $r.Out

# A fake aws in local/bin, which Find-Tool prefers. $env:FAKE_AWS picks the failures, e.g. 'start=denied send=accepted'.
@'
Add-Content -Path $env:FAKE_AWS_LOG -Value ($args -join ' ')
$a = $args -join ' '
function Has([string]$Key) { " $env:FAKE_AWS " -like "* $Key *" }
function Fail([string]$Code, [string]$Op) {
    [Console]::Error.WriteLine("aws: [ERROR]: An error occurred ($Code) when calling the $Op operation: User: arn:aws:sts::111122223333:assumed-role/Tester/me is not authorized")
    exit 254
}
if ($a -like '--version*') { 'aws-cli/2.0.0 fake'; exit 0 }
if ($a -like '*describe-instance-information*') { if (Has 'describe=denied') { Fail AccessDeniedException DescribeInstanceInformation }; "i-0aaa`tConnectionLost"; "i-0bbb`tOnline"; exit 0 }
if ($a -like '*describe-instances*') { if (Has 'ec2=denied') { Fail UnauthorizedOperation DescribeInstances }; 'web-test-1'; exit 0 }
if ($a -like '*start-session*') {
    if (Has 'start=denied') { Fail AccessDeniedException StartSession }
    [Console]::Out.WriteLine("`nStarting session with SessionId: fake-session-1`nPort 55555 opened for sessionId fake-session-1.`nWaiting for connections...")
    [Console]::Out.Flush()
    Set-Content -Path $env:FAKE_AWS_PID -Value $PID
    Start-Sleep 120
    exit 0
}
if ($a -like '*send-command*') {
    if (Has 'send=denied') { Fail AccessDeniedException SendCommand }
    if (Has 'send=accepted') { 'cmd-123'; exit 0 }
    [Console]::Error.WriteLine('aws: [ERROR]: An error occurred (InvalidParameters) when calling the SendCommand operation: Parameters provided in document are invalid or not supported.')
    exit 254
}
if ($a -like '*terminate-session*' -or $a -like '*cancel-command*') { exit 0 }
exit 1
'@ | Set-Content -Path (Join-Path $repo 'local\bin\fake-aws.ps1')
Set-Content -Path (Join-Path $repo 'local\bin\aws.cmd') -Value '@powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fake-aws.ps1" %*' -Encoding ASCII
$awsLog = Join-Path $root 'aws-calls.log'
$env:FAKE_AWS_LOG = $awsLog
$env:FAKE_AWS_PID = Join-Path $root 'aws-session.pid'
function RunSsm([string]$Fake, [string[]]$Extra = @()) {
    $env:FAKE_AWS = $Fake
    Set-Content -Path $awsLog -Value $null
    Remove-Item -Force -ErrorAction SilentlyContinue $env:FAKE_AWS_PID
    Run (@('check-ssm', '--profile', 'tester') + $Extra)
}
function Calls([string]$Pattern) { @(Get-Content $awsLog | Where-Object { $_ -match $Pattern }) }

$r = RunSsm 'describe=denied'
Expect 'check-ssm reports AccessDenied on describe and stops' ($r.Code -eq 1 -and $r.Out -ceq 'fail ssm-visible AccessDenied' -and -not (Calls 'start-session').Count) $r.Out

$r = RunSsm '' @('--instance', 'i-0aaa')
Expect 'check-ssm refuses an --instance that is not Online' ($r.Code -eq 1 -and $r.Out -ceq "ok ssm-visible 2 instances`nfail target i-0aaa is ConnectionLost" -and -not (Calls 'start-session').Count) $r.Out

$r = RunSsm 'start=denied send=denied'
Expect 'check-ssm reports AccessDenied on start-session and send-command, no account ids' ($r.Code -eq 1 -and $r.Out -ceq "ok ssm-visible 2 instances`nfail port-forward AccessDenied`nfail read-commands AccessDenied") $r.Out

$r = RunSsm ''
$sessionPid = [int](Get-Content $env:FAKE_AWS_PID)
$alive = Get-Process -Id $sessionPid -ErrorAction SilentlyContinue
Expect 'check-ssm success names the first Online instance by its Name tag' ($r.Code -eq 0 -and $r.Out -ceq "ok ssm-visible 2 instances`nok port-forward web-test-1`nok read-commands") $r.Out
Expect 'check-ssm terminates the session and kills the session process' ((Calls 'terminate-session .*--session-id fake-session-1').Count -eq 1 -and -not $alive -and (Calls 'start-session .*--target i-0bbb').Count -eq 1) (Get-Content -Raw $awsLog)
Expect 'check-ssm probes send-command with no commands parameter' ((Calls 'send-command .*--document-name AWS-RunShellScript --parameters \{\}').Count -eq 1) (Get-Content -Raw $awsLog)
if ($alive) { Stop-Process -Id $sessionPid -Force }

$r = RunSsm 'ec2=denied send=accepted'
Expect 'check-ssm cancels a send-command the API unexpectedly accepted' ($r.Code -eq 1 -and $r.Out -ceq "ok ssm-visible 2 instances`nok port-forward i-0bbb`nfail read-commands probe unexpectedly accepted; cancelled cmd-123" -and (Calls 'cancel-command --command-id cmd-123').Count -eq 1) $r.Out
Get-Process -Id ([int](Get-Content $env:FAKE_AWS_PID)) -ErrorAction SilentlyContinue | Stop-Process -Force

Remove-Item -Recurse -Force $root
Write-Output "$(if ($Script:Failed) { 'FAILED' } else { 'ALL PASSED' }) ($Shell)"
exit [int]($Script:Failed -gt 0)
