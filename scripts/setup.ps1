<#
Sets up ai-tools without admin rights. Runs on Windows PowerShell 5.1 and pwsh 7.

  powershell -ExecutionPolicy Bypass -File scripts/setup.ps1 <command> [options]

Commands
  doctor                       one line per component: ok|missing|needs-config <name> <detail>
  tools                        install atlassian-mcp, kion, aws, session-manager-plugin into local/
  env                          create .env with empty Atlassian keys (never overwrites values)
  mcp-config                   write .cursor/mcp.json for the atlassian server (keeps other servers)
  path                         add local/bin to the user PATH
  kion-config --url <url>      create ~/.kion.yml if it does not exist
  aws-profile --name <n> --account <12 digits> --role <role> [--allow-prod]
  check-atlassian              call <site>/rest/api/3/myself with the .env credentials
  check-aws --profile <n>      run aws sts get-caller-identity for a profile
  check-ssm --profile <n> [--instance <id>]  check SSM port forwarding and run-command rights; runs nothing on hosts
  all                          tools, env, mcp-config, path, then doctor

Options
  --home <dir>                 use <dir> instead of your home folder for .kion.yml and .aws/config
  --dry-run                    path: show the change without making it
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Output "fail setup PowerShell is in $($ExecutionContext.SessionState.LanguageMode) mode on this device (IT policy), which blocks this script; ask IT or run the steps by hand"
    exit 2
}
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$Command = if ($args.Count -gt 0) { [string]$args[0] } else { 'help' }
$Opt = @{}
$Flag = @{}
for ($i = 1; $i -lt $args.Count; $i++) {
    $a = [string]$args[$i]
    if ($a -eq '--allow-prod' -or $a -eq '--dry-run') { $Flag[$a.Substring(2)] = $true }
    elseif ($a -in '--url', '--name', '--account', '--role', '--profile', '--instance', '--home') {
        if ($i + 1 -ge $args.Count) { Write-Output "fail usage $a needs a value"; exit 2 }
        $Opt[$a.Substring(2)] = [string]$args[++$i]
    }
    else { Write-Output "fail usage unexpected argument: $a"; exit 2 }
}

$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$Local = Join-Path $Repo 'local'
$Bin = Join-Path $Local 'bin'
$Stage = Join-Path $Local 'tmp'
$Logs = Join-Path $Local 'logs'
$EnvFile = Join-Path $Repo '.env'
$McpFile = Join-Path $Repo '.cursor\mcp.json'
$McpExe = Join-Path $Bin 'atlassian-mcp.exe'
$KionExe = Join-Path $Bin 'kion.exe'
$UserHome = if ($Opt.home) { [IO.Path]::GetFullPath($Opt.home) } else { $HOME }
$KionYml = Join-Path $UserHome '.kion.yml'
$AwsConfig = Join-Path $UserHome '.aws\config'
$Release = 'https://github.com/collin-bah/ai-tools/releases/latest/download'
$AtlassianKeys = 'ATLASSIAN_SITE_URL', 'ATLASSIAN_ACCOUNT_EMAIL', 'ATLASSIAN_API_TOKEN'
$EnvTemplateKeys = $AtlassianKeys + 'ATLASSIAN_ALLOW_DELETE'
$KionModule = 'github.com/kionsoftware/kion-cli@v0.18.0'

# ---------- helpers ----------

function Slash([string]$Path) { $Path -replace '\\', '/' }

function Result([string]$State, [string]$Detail) { [pscustomobject]@{ State = $State; Detail = $Detail } }

function Ensure-Dir([string]$Dir) { if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Force $Dir | Out-Null } }

function New-Stage([string]$Name) {
    $dir = Join-Path $Stage $Name
    if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
    New-Item -ItemType Directory -Force $dir | Out-Null
    $dir
}

function Get-Rid {
    $arch = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
    if ($arch -eq 'ARM64') { 'win-arm64' } else { 'win-x64' }
}

function Write-Utf8([string]$Path, [string]$Text) {
    Ensure-Dir (Split-Path $Path -Parent)
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, $Text, (New-Object Text.UTF8Encoding $false))
    Move-Item -Force $tmp $Path
}

function Read-Lines([string]$Path) {
    if (Test-Path $Path) { @(Get-Content -Path $Path -Encoding UTF8) } else { @() }
}

function Write-LinesIfChanged([string]$Path, [string[]]$Lines) {
    $text = ($Lines -join "`n") + "`n"
    if (Test-Path $Path) {
        if (((Get-Content -Raw -Encoding UTF8 $Path) -replace "`r`n", "`n") -ceq $text) { return 'unchanged' }
        $backup = "$Path.bak-$(Get-Date -Format yyyyMMddHHmmssfff)"
        Copy-Item $Path $backup
        Write-Utf8 $Path $text
        return "updated (backup $(Slash $backup))"
    }
    Write-Utf8 $Path $text
    'created'
}

function Get-ErrorReason($Err) {
    $resp = $Err.Exception.Response
    if ($resp -and $resp.StatusCode) { return "HTTP $([int]$resp.StatusCode)" }
    ($Err.Exception.Message -split "`n")[0].Trim()
}

function Get-Download([string]$Url, [string]$Dest) {
    Invoke-WebRequest -Uri $Url -OutFile "$Dest.part" -UseBasicParsing
    Move-Item -Force "$Dest.part" $Dest
}

# Native stderr lines arrive as ErrorRecords. 5.1 keeps the text in TargetObject (a blank line stringifies as
# "System.Management.Automation.RemoteException"); 7 leaves TargetObject null and puts the text in the message.
filter ConvertTo-Line {
    if ($_ -isnot [Management.Automation.ErrorRecord]) { "$_" }
    elseif ($null -ne $_.TargetObject) { [string]$_.TargetObject }
    else { $_.Exception.Message }
}

function Invoke-Quiet([string]$Exe, [string[]]$ArgList) {
    $ErrorActionPreference = 'Continue'
    try { $out = @(& $Exe @ArgList 2>&1 | ConvertTo-Line); $code = $LASTEXITCODE }
    catch { $out = @($_.Exception.Message); $code = -1 }
    [pscustomobject]@{ Code = $code; Out = $out }
}

function Invoke-Logged([string]$Log, [string]$Cwd, [string]$Exe, [string[]]$ArgList) {
    $ErrorActionPreference = 'Continue'
    Ensure-Dir $Logs
    Push-Location $Cwd
    try { & $Exe @ArgList *>&1 | ConvertTo-Line | Set-Content -Path $Log -Encoding UTF8; $code = $LASTEXITCODE }
    finally { Pop-Location }
    $code
}

function Find-Tool([string]$Name) {
    $candidates = @((Join-Path $Bin "$Name.exe"), (Join-Path $Bin "$Name.cmd"))
    $onPath = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onPath) { $candidates += $onPath.Path }
    foreach ($c in $candidates) {
        if (-not (Test-Path $c)) { continue }
        $r = Invoke-Quiet $c @('--version')
        if ($r.Code -eq 0) { return [pscustomobject]@{ Path = $c; Version = (($r.Out -join ' ') -split '\s+')[0] } }
    }
}

function Install-ReleaseZip([string]$Asset, [string]$File) {
    $work = New-Stage $Asset
    $zip = Join-Path $work $Asset
    Get-Download "$Release/$Asset" $zip
    Expand-Archive -Path $zip -DestinationPath (Join-Path $work 'x') -Force
    $found = Get-ChildItem (Join-Path $work 'x') -Recurse -Filter $File | Select-Object -First 1
    if (-not $found) { throw "$Asset has no $File inside" }
    Ensure-Dir $Bin
    Move-Item -Force $found.FullName (Join-Path $Bin $File)
    Remove-Item -Recurse -Force $work
}

function Read-DotEnv {
    $values = @{}
    foreach ($line in (Read-Lines $EnvFile)) {
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$') { $values[$Matches[1]] = $Matches[2].Trim().Trim([char[]]@('"', "'")) }
    }
    $values
}

function Get-McpServer {
    [pscustomobject]@{ command = (Slash $McpExe); args = @('--stdio', '--env-file', (Slash $EnvFile)) }
}

function Get-UserPathEntries { @(([string][Environment]::GetEnvironmentVariable('Path', 'User')) -split ';' | Where-Object { $_ }) }

function Test-SamePath([string]$A, [string]$B) { $A.TrimEnd('\', '/') -ieq $B.TrimEnd('\', '/') }

function Slice([string[]]$Items, [int]$From, [int]$To) { if ($From -gt $To -or $From -ge $Items.Count) { @() } else { $Items[$From..$To] } }

function Copy-Ordered($Source) { $copy = [ordered]@{}; foreach ($k in $Source.Keys) { $copy[$k] = $Source[$k] }; $copy }

# ~/.kion.yml has a top-level `favorites:` list. Update the named item in place or append one.
function Set-KionFavorite([string[]]$Lines, [string]$Name, [string]$Account, [string]$Role) {
    $lines = @($Lines | Where-Object { $null -ne $_ })
    $fields = [ordered]@{ account = "`"$Account`""; cloud_access_role = "`"$Role`"" }
    $block = { param($ind) @("$ind- name: `"$Name`"") + @($fields.Keys | ForEach-Object { "$ind  ${_}: $($fields[$_])" }) }
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^favorites:\s*(\[\s*\])?\s*(#.*)?$') { $start = $i; break } }
    if ($start -lt 0) { return @($lines) + 'favorites:' + (& $block '  ') }
    if ($lines[$start] -match '\[') {
        return @(Slice $lines 0 ($start - 1)) + 'favorites:' + (& $block '  ') + @(Slice $lines ($start + 1) ($lines.Count - 1))
    }
    $last = $start
    $end = $start + 1
    while ($end -lt $lines.Count -and ($lines[$end] -eq '' -or $lines[$end] -match '^[\s#-]')) {
        if ($lines[$end] -notmatch '^\s*(#.*)?$') { $last = $end }
        $end++
    }
    $items = @()
    for ($i = $start + 1; $i -le $last; $i++) {
        if ($lines[$i] -match '^(\s*)-\s') { $items += [pscustomobject]@{ From = $i; Indent = $Matches[1] } }
    }
    $indent = if ($items.Count) { $items[0].Indent } else { '  ' }
    $insertAfter = $last
    $insert = & $block $indent
    for ($n = 0; $n -lt $items.Count; $n++) {
        $from = $items[$n].From
        $to = if ($n + 1 -lt $items.Count) { $items[$n + 1].From - 1 } else { $last }
        $isMatch = $false
        for ($i = $from; $i -le $to; $i++) {
            if ($lines[$i] -match '^\s*-?\s*name:\s*["'']?(.*?)["'']?\s*(#.*)?$' -and $Matches[1] -ceq $Name) { $isMatch = $true }
        }
        if (-not $isMatch) { continue }
        $missing = Copy-Ordered $fields
        for ($i = $from; $i -le $to; $i++) {
            foreach ($key in $fields.Keys) {
                if ($lines[$i] -match "^(\s*-?\s*)${key}:") { $lines[$i] = "$($Matches[1])${key}: $($fields[$key])"; $missing.Remove($key) }
            }
        }
        $insertAfter = $to
        $insert = @($missing.Keys | ForEach-Object { "$($items[$n].Indent)  ${_}: $($missing[$_])" })
        break
    }
    if (-not $insert.Count) { return $lines }
    @(Slice $lines 0 $insertAfter) + $insert + @(Slice $lines ($insertAfter + 1) ($lines.Count - 1))
}

# ~/.aws/config is INI. Update keys inside [profile <name>] in place or append the section.
function Set-AwsProfile([string[]]$Lines, [string]$Name, $Values) {
    $lines = @($Lines | Where-Object { $null -ne $_ })
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match "^\s*\[\s*profile\s+$([regex]::Escape($Name))\s*\]\s*$") { $start = $i; break } }
    if ($start -lt 0) {
        $section = @("[profile $Name]") + @($Values.Keys | ForEach-Object { "$_ = $($Values[$_])" })
        if ($lines.Count -and $lines[-1] -ne '') { $section = @('') + $section }
        return $lines + $section
    }
    $missing = Copy-Ordered $Values
    $last = $start
    for ($i = $start + 1; $i -lt $lines.Count -and $lines[$i] -notmatch '^\s*\['; $i++) {
        if ($lines[$i] -notmatch '^\s*([#;].*)?$') { $last = $i }
        foreach ($key in $Values.Keys) {
            if ($lines[$i] -match "^\s*$key\s*=") { $lines[$i] = "$key = $($Values[$key])"; $missing.Remove($key) }
        }
    }
    $insert = @($missing.Keys | ForEach-Object { "$_ = $($missing[$_])" })
    if (-not $insert.Count) { return $lines }
    @(Slice $lines 0 $last) + $insert + @(Slice $lines ($last + 1) ($lines.Count - 1))
}

# ---------- step registry: doctor, tools, all, and the single-step commands iterate this ----------

$Steps = [ordered]@{}

$Steps['atlassian-mcp'] = @{
    Check   = { if (Test-Path $McpExe) { Result ok (Slash $McpExe) } else { Result missing "$(Slash $McpExe) not found" } }
    Install = {
        $rid = Get-Rid
        $asset = "atlassian-mcp-$rid.zip"
        try { Install-ReleaseZip $asset 'atlassian-mcp.exe'; return "downloaded $asset" }
        catch { $why = "release download failed ($(Get-ErrorReason $_))" }
        $src = Join-Path $Repo 'servers\atlassian-mcp'
        $sdk = $false
        if (Get-Command dotnet -ErrorAction SilentlyContinue) { Push-Location $src; try { $sdk = (Invoke-Quiet dotnet @('--version')).Code -eq 0 } finally { Pop-Location } }
        if (-not $sdk) { throw "$why and no .NET 10 SDK to build it; ask a maintainer to publish a release" }
        $out = New-Stage 'atlassian-mcp-publish'
        $log = Join-Path $Logs 'atlassian-mcp-publish.log'
        $code = Invoke-Logged $log $src dotnet @('publish', 'src/GovCloud.AtlassianMcp', '-c', 'Release', '-r', $rid, '--self-contained',
            '-p:PublishSingleFile=true', '-p:AssemblyName=atlassian-mcp', '-o', $out)
        if ($code -ne 0) { throw "$why and dotnet publish failed (exit $code, log $(Slash $log))" }
        Ensure-Dir $Bin
        Move-Item -Force (Join-Path $out 'atlassian-mcp.exe') $McpExe
        Remove-Item -Recurse -Force $out
        "built from source with dotnet; $why"
    }
}

$Steps['env'] = @{
    Check   = {
        if (-not (Test-Path $EnvFile)) { return Result missing "$(Slash $EnvFile) not found" }
        $values = Read-DotEnv
        $empty = @($AtlassianKeys | Where-Object { -not $values[$_] })
        if ($empty.Count) { Result needs-config "$(Slash $EnvFile) fill in: $($empty -join ' ')" } else { Result ok (Slash $EnvFile) }
    }
    Install = {
        $existing = Read-DotEnv
        $add = @($EnvTemplateKeys | Where-Object { -not $existing.ContainsKey($_) })
        if (-not $add.Count) { return "kept $(Slash $EnvFile)" }
        $lines = @(Read-Lines $EnvFile) + @($add | ForEach-Object { "$_=" })
        $how = if (Test-Path $EnvFile) { 'added empty keys to' } else { 'created' }
        Write-Utf8 $EnvFile (($lines -join "`n") + "`n")
        "$how $(Slash $EnvFile)"
    }
}

$Steps['mcp-config'] = @{
    Check   = {
        if (-not (Test-Path $McpFile)) { return Result missing "$(Slash $McpFile) not found" }
        try { $j = Get-Content -Raw -Encoding UTF8 $McpFile | ConvertFrom-Json } catch { return Result needs-config "$(Slash $McpFile) is not valid JSON" }
        $s = if ($j -and $j.mcpServers) { $j.mcpServers.atlassian } else { $null }
        if (-not $s) { return Result missing "no atlassian server in $(Slash $McpFile)" }
        $want = Get-McpServer
        if ($s.command -eq $want.command -and (@($s.args) -join "`n") -eq ($want.args -join "`n")) { Result ok "atlassian -> $($want.command)" }
        else { Result needs-config "atlassian points at $($s.command)" }
    }
    Install = {
        $j = $null
        if (Test-Path $McpFile) {
            try { $j = Get-Content -Raw -Encoding UTF8 $McpFile | ConvertFrom-Json } catch { throw "$(Slash $McpFile) is not valid JSON; fix or delete it, then rerun" }
        }
        if ($null -eq $j) { $j = [pscustomobject]@{} }
        if ($null -eq $j.mcpServers) { $j | Add-Member -NotePropertyName mcpServers -NotePropertyValue ([pscustomobject]@{}) -Force }
        $j.mcpServers | Add-Member -NotePropertyName atlassian -NotePropertyValue (Get-McpServer) -Force
        $result = Write-LinesIfChanged $McpFile @(($j | ConvertTo-Json -Depth 20) -replace "`r`n", "`n")
        "$result $(Slash $McpFile)"
    }
}

$Steps['path'] = @{
    Check   = {
        if (@(Get-UserPathEntries | Where-Object { Test-SamePath $_ $Bin }).Count) { Result ok "$(Slash $Bin) on user PATH" }
        else { Result missing "$(Slash $Bin) not on user PATH" }
    }
    Install = {
        if ($Flag['dry-run']) { return "dry run: would append $Bin to the user PATH" }
        $entries = @(Get-UserPathEntries) + $Bin
        [Environment]::SetEnvironmentVariable('Path', ($entries -join ';'), 'User')
        "added $(Slash $Bin) to user PATH; restart Grok Build to pick it up"
    }
}

$Steps['aws'] = @{
    Check   = { $t = Find-Tool aws; if ($t) { Result ok "$(Slash $t.Path) $($t.Version)" } else { Result missing 'aws cli not found' } }
    Install = {
        $work = New-Stage 'awscli'
        $msi = Join-Path $work 'AWSCLIV2.msi'
        Get-Download 'https://awscli.amazonaws.com/AWSCLIV2.msi' $msi
        Ensure-Dir $Logs
        $target = Join-Path $Local 'awscli'
        $log = Join-Path $Logs 'awscli-msiexec.log'
        $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList @('/a', "`"$msi`"", '/qn', "TARGETDIR=`"$target`"", '/l*v', "`"$log`"")
        if ($p.ExitCode -ne 0) { throw "msiexec /a exited $($p.ExitCode) (log $(Slash $log))" }
        if (-not (Test-Path (Join-Path $target 'Amazon\AWSCLIV2\aws.exe'))) { throw "aws.exe missing after extract (log $(Slash $log))" }
        Ensure-Dir $Bin
        Set-Content -Path (Join-Path $Bin 'aws.cmd') -Value '@"%~dp0..\awscli\Amazon\AWSCLIV2\aws.exe" %*' -Encoding ASCII
        Remove-Item -Recurse -Force $work
        "extracted to $(Slash $target) with local/bin/aws.cmd shim"
    }
}

$Steps['session-manager-plugin'] = @{
    Check   = { $t = Find-Tool session-manager-plugin; if ($t) { Result ok "$(Slash $t.Path) $($t.Version)" } else { Result missing 'session-manager-plugin not found' } }
    Install = {
        $work = New-Stage 'session-manager-plugin'
        $zip = Join-Path $work 'SessionManagerPlugin.zip'
        Get-Download 'https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPlugin.zip' $zip
        Expand-Archive -Path $zip -DestinationPath (Join-Path $work 'outer') -Force
        $target = Join-Path $Local 'sessionmanagerplugin'
        Expand-Archive -Path (Join-Path $work 'outer\package.zip') -DestinationPath $target -Force
        Ensure-Dir $Bin
        Copy-Item -Force (Join-Path $target 'bin\session-manager-plugin.exe') $Bin
        Remove-Item -Recurse -Force $work
        "installed to $(Slash $Bin)"
    }
}

$Steps['kion'] = @{
    Check   = { if (Test-Path $KionExe) { Result ok (Slash $KionExe) } else { Result missing "$(Slash $KionExe) not found" } }
    Install = {
        $asset = "kion-$(Get-Rid).zip"
        try { Install-ReleaseZip $asset 'kion.exe'; return "downloaded $asset" }
        catch { $why = "release download failed ($(Get-ErrorReason $_))" }
        if (-not (Get-Command go -ErrorAction SilentlyContinue)) { throw "$why and no Go toolchain to build it; ask a maintainer to publish a release" }
        $gobin = New-Stage 'kion-gobin'
        $log = Join-Path $Logs 'kion-go-install.log'
        $saved = $env:GOBIN
        $env:GOBIN = $gobin
        try { $code = Invoke-Logged $log $Repo go @('install', $KionModule) } finally { $env:GOBIN = $saved }
        if ($code -ne 0) { throw "$why and go install failed (exit $code, log $(Slash $log))" }
        Ensure-Dir $Bin
        Move-Item -Force (Join-Path $gobin 'kion-cli.exe') $KionExe
        Remove-Item -Recurse -Force $gobin
        "built with go install $KionModule; $why"
    }
}

$Steps['kion-config'] = @{
    Check   = {
        if (-not (Test-Path $KionYml)) { return Result missing "$(Slash $KionYml) not found" }
        $text = Get-Content -Raw -Encoding UTF8 $KionYml
        $empty = @('url', 'api_key' | Where-Object { $text -notmatch "(?m)^[ \t]+${_}:[ \t]*[""']?[^\s""'#]" })
        if ($empty.Count) { Result needs-config "$(Slash $KionYml) fill in: $($empty -join ' ')" } else { Result ok (Slash $KionYml) }
    }
    Install = {
        if (Test-Path $KionYml) { return "kept $(Slash $KionYml)" }
        if ($Opt.url -notmatch '^https?://[^\s/]+') { throw 'needs --url https://<your kion host>' }
        Write-Utf8 $KionYml ("kion:`n  url: $($Opt.url)`n  api_key: `"`"`n  default_region: us-east-1`nfavorites: []`n")
        "created $(Slash $KionYml)"
    }
}

$Steps['aws-profiles'] = @{
    Check = {
        $names = @()
        $current = $null
        foreach ($line in (Read-Lines $AwsConfig)) {
            if ($line -match '^\s*\[\s*(?:profile\s+)?([^\]]+?)\s*\]') { $current = $Matches[1] }
            elseif ($current -and $line -match '^\s*credential_process\s*=.*kion') { $names += $current }
        }
        if ($names.Count) { Result ok ($names -join ',') } else { Result missing "no profiles in $(Slash $AwsConfig) use kion" }
    }
}

$ToolSteps = 'atlassian-mcp', 'kion', 'aws', 'session-manager-plugin'
$Script:Failures = 0

function Invoke-Check([string]$Name) {
    try { & $Steps[$Name].Check } catch { Result fail "check error: $($_.Exception.Message)" }
}

function Invoke-Doctor { foreach ($name in $Steps.Keys) { $r = Invoke-Check $name; Write-Output "$($r.State) $name $($r.Detail)" } }

function Invoke-Steps([string[]]$Names) {
    foreach ($name in $Names) {
        $before = Invoke-Check $name
        if ($before.State -eq 'ok') { Write-Output "ok $name $($before.Detail) (already done)"; continue }
        try { $msg = @(& $Steps[$name].Install) | Select-Object -Last 1 }
        catch { $Script:Failures++; Write-Output "fail $name $($_.Exception.Message)"; continue }
        $after = Invoke-Check $name
        Write-Output "$($after.State) $name $msg; $($after.Detail)"
    }
}

# ---------- commands that take arguments; each prints one line and sets $Script:Code ----------

$Script:Code = 0
function Done([int]$Code, [string]$Line) { $Script:Code = $Code; Write-Output $Line }

function Invoke-AwsProfile {
    $name = $Opt.name; $account = $Opt.account; $role = $Opt.role
    if ($name -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { return Done 2 'fail aws-profile --name must be letters, digits, dot, dash or underscore' }
    if ($account -notmatch '^\d{12}$') { return Done 2 'fail aws-profile --account must be 12 digits' }
    if ($role -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._+=,@-]*$') { return Done 2 'fail aws-profile --role is required (letters, digits, spaces, ._+=,@-)' }
    if ("$name $role" -match 'prod' -and -not $Flag['allow-prod']) {
        return Done 1 "fail aws-profile refusing '$name': the name or role contains 'prod'; rerun with --allow-prod only if you are sure"
    }
    if (-not (Test-Path $KionYml)) { return Done 1 "fail aws-profile $(Slash $KionYml) not found; run kion-config --url <url> first" }
    $kion = Write-LinesIfChanged $KionYml (Set-KionFavorite (Read-Lines $KionYml) $name $account $role)
    $values = [ordered]@{ credential_process = "`"$(Slash $KionExe)`" favorite --credential-process $name"; region = 'us-east-1' }
    $aws = Write-LinesIfChanged $AwsConfig (Set-AwsProfile (Read-Lines $AwsConfig) $name $values)
    Done 0 "ok aws-profile $name kion favorite $kion in $(Slash $KionYml); aws profile $aws in $(Slash $AwsConfig)"
}

function Invoke-CheckAtlassian {
    if (-not (Test-Path $EnvFile)) { return Done 1 "fail no .env at $(Slash $EnvFile); run the env command first" }
    $v = Read-DotEnv
    $empty = @($AtlassianKeys | Where-Object { -not $v[$_] })
    if ($empty.Count) { return Done 1 "fail .env is missing values for: $($empty -join ' ')" }
    $pair = "$($v.ATLASSIAN_ACCOUNT_EMAIL):$($v.ATLASSIAN_API_TOKEN)"
    $headers = @{ Authorization = "Basic $([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair)))"; Accept = 'application/json' }
    try { $me = Invoke-RestMethod -Uri "$($v.ATLASSIAN_SITE_URL.TrimEnd('/'))/rest/api/3/myself" -Headers $headers -UseBasicParsing -TimeoutSec 30 }
    catch { return Done 1 "fail $(Get-ErrorReason $_)" }
    if (-not $me.displayName) { return Done 1 'fail unexpected response (is ATLASSIAN_SITE_URL your https://<site>.atlassian.net address?)' }
    Done 0 "ok $($me.displayName)"
}

function Invoke-CheckAws {
    if (-not $Opt.profile) { return Done 2 'fail check-aws needs --profile <name>' }
    $aws = Find-Tool aws
    if (-not $aws) { return Done 1 'fail aws cli not found; run the tools command first' }
    $r = Invoke-Quiet $aws.Path @('sts', 'get-caller-identity', '--profile', $Opt.profile, '--query', 'Arn', '--output', 'text')
    $text = Get-Masked $r.Out
    if ($r.Code -ne 0) { return Done 1 "fail $text" }
    Done 0 "ok $text"
}

function Get-Masked([string[]]$Lines) { ((($Lines | Where-Object { $_.Trim() }) -join ' ') -replace '\b\d{12}\b', '************').Trim() }

function Get-AwsReason([string[]]$Lines) {
    $text = Get-Masked $Lines
    if (-not $text) { return 'no output from aws' }
    if ($text -match 'AccessDenied|UnauthorizedOperation|not authorized') { return 'AccessDenied' }
    if ($text -match 'An error occurred \((\w+)\)') { return $Matches[1] }
    if ($text.Length -gt 120) { $text.Substring(0, 120) } else { $text }
}

function Write-Check([string]$Name, $R) {
    if ($R.State -ne 'ok') { $Script:Code = 1 }
    "$($R.State) $Name $($R.Detail)".TrimEnd()
}

# The session-manager-plugin child keeps the session open until it is killed, so cleanup must also kill the process tree.
function Test-PortForward([string]$Aws, [string]$Id, [string]$Label) {
    $dir = New-Stage 'check-ssm'
    $files = (Join-Path $dir 'out.txt'), (Join-Path $dir 'err.txt')
    $read = { (@($files | ForEach-Object { Get-Content -Raw -ErrorAction SilentlyContinue $_ }) -join "`n") }
    $proc = $null
    try {
        $proc = Start-Process -FilePath $Aws -NoNewWindow -PassThru -RedirectStandardOutput $files[0] -RedirectStandardError $files[1] -ArgumentList @(
            'ssm', 'start-session', '--profile', $Opt.profile, '--target', $Id,
            '--document-name', 'AWS-StartPortForwardingSession', '--parameters', 'portNumber=80,localPortNumber=0')
        $deadline = (Get-Date).AddSeconds(20)
        while ($true) {
            if ((& $read) -match 'Waiting for connections|opened for sessionId') { return Result ok $Label }
            if ($proc.HasExited) { return Result fail (Get-AwsReason ((& $read) -split "`n")) }
            if ((Get-Date) -gt $deadline) { return Result fail 'no session after 20s' }
            Start-Sleep -Milliseconds 250
        }
    }
    finally {
        if ((& $read) -cmatch 'SessionId: (\S+)') { Invoke-Quiet $Aws @('ssm', 'terminate-session', '--session-id', $Matches[1], '--profile', $Opt.profile) | Out-Null }
        if ($proc -and -not $proc.HasExited) { & taskkill.exe /PID $proc.Id /T /F 2>&1 | Out-Null; $proc.WaitForExit(5000) | Out-Null }
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $dir
    }
}

# AWS-RunShellScript requires `commands`, so an authorized caller gets InvalidParameters and nothing is queued.
function Test-ReadCommands([string]$Aws, [string]$Id) {
    $p = '--profile', $Opt.profile
    $r = Invoke-Quiet $Aws (@('ssm', 'send-command', '--instance-ids', $Id, '--document-name', 'AWS-RunShellScript', '--parameters', '{}',
            '--query', 'Command.CommandId', '--output', 'text') + $p)
    if ($r.Code -eq 0) {
        $commandId = ($r.Out -join ' ').Trim()
        Invoke-Quiet $Aws (@('ssm', 'cancel-command', '--command-id', $commandId) + $p) | Out-Null
        return Result fail "probe unexpectedly accepted; cancelled $commandId"
    }
    $why = Get-AwsReason $r.Out
    if ($why -in 'InvalidParameters', 'ValidationException') { Result ok '' } else { Result fail $why }
}

function Invoke-CheckSsm {
    if (-not $Opt.profile) { return Done 2 'fail check-ssm needs --profile <name>' }
    $aws = Find-Tool aws
    if (-not $aws) { return Done 1 'fail aws cli not found; run the tools command first' }
    $env:Path = "$Bin;$env:Path"
    $p = '--profile', $Opt.profile
    $r = Invoke-Quiet $aws.Path (@('ssm', 'describe-instance-information', '--query', 'InstanceInformationList[].[InstanceId,PingStatus]', '--output', 'text') + $p)
    if ($r.Code -ne 0) { return Write-Check 'ssm-visible' (Result fail (Get-AwsReason $r.Out)) }
    $managed = @($r.Out | Where-Object { $_.Trim() } | ForEach-Object { $id, $ping = $_.Trim() -split '\s+'; [pscustomobject]@{ Id = $id; Ping = $ping } })
    if (-not $managed.Count) { return Write-Check 'ssm-visible' (Result fail 'no SSM-managed instances in this account') }
    Write-Check 'ssm-visible' (Result ok "$($managed.Count) instances")

    if ($Opt.instance) {
        $target = $managed | Where-Object { $_.Id -eq $Opt.instance } | Select-Object -First 1
        if (-not $target) { return Write-Check 'target' (Result fail "$($Opt.instance) is not SSM-managed in this account") }
        if ($target.Ping -ne 'Online') { return Write-Check 'target' (Result fail "$($target.Id) is $($target.Ping)") }
    }
    else {
        $target = $managed | Where-Object { $_.Ping -eq 'Online' } | Select-Object -First 1
        if (-not $target) { return Write-Check 'target' (Result fail 'no SSM-managed instance is Online') }
    }
    $n = Invoke-Quiet $aws.Path (@('ec2', 'describe-instances', '--instance-ids', $target.Id, '--query', "Reservations[0].Instances[0].Tags[?Key=='Name'].Value", '--output', 'text') + $p)
    $name = Get-Masked $n.Out
    $label = if ($n.Code -eq 0 -and $name -and $name -ne 'None') { $name } else { $target.Id }

    Write-Check 'port-forward' (Test-PortForward $aws.Path $target.Id $label)
    Write-Check 'read-commands' (Test-ReadCommands $aws.Path $target.Id)
}

# ---------- dispatch ----------

switch ($Command) {
    'doctor' { Invoke-Doctor; exit 0 }
    'tools' { Invoke-Steps $ToolSteps; exit [int]($Script:Failures -gt 0) }
    { $_ -in 'env', 'mcp-config', 'path', 'kion-config' } { Invoke-Steps @($Command); exit [int]($Script:Failures -gt 0) }
    'aws-profile' { Invoke-AwsProfile; exit $Script:Code }
    'check-atlassian' { Invoke-CheckAtlassian; exit $Script:Code }
    'check-aws' { Invoke-CheckAws; exit $Script:Code }
    'check-ssm' { Invoke-CheckSsm; exit $Script:Code }
    'all' { Invoke-Steps ($ToolSteps + 'env', 'mcp-config', 'path'); Invoke-Doctor; exit [int]($Script:Failures -gt 0) }
    default {
        (Get-Content $PSCommandPath -TotalCount 21 | Select-Object -Skip 1) -join "`n"
        exit [int]($Command -ne 'help')
    }
}
