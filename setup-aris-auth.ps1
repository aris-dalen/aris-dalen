[CmdletBinding()]
param(
    [ValidateSet('Setup', 'PreCommit')]
    [string]$Mode = 'Setup'
)

$ErrorActionPreference = 'Stop'
$script:RepoRoot = $PSScriptRoot
$script:SecretsPath = 'C:\Users\Doc\_grynibor-secrets\gmail-coworkers-secrets.json'
$script:ExpectedOrigin = 'git@github-aris:aris-dalen/aris-dalen.git'
$script:GpgExe = 'C:\Program Files\Git\usr\bin\gpg.exe'
$script:GpgConf = 'C:\Program Files\Git\usr\bin\gpgconf.exe'
$script:GpgPreset = 'C:\Program Files\Git\usr\lib\gnupg\gpg-preset-passphrase.exe'
$script:SshExe = 'C:\WINDOWS\System32\OpenSSH\ssh.exe'
$script:SshKeygen = 'C:\WINDOWS\System32\OpenSSH\ssh-keygen.exe'
$script:SshConfig = "$env:USERPROFILE\.ssh\config"
$script:AgentConfig = "$env:USERPROFILE\.gnupg\gpg-agent.conf"

function Get-ArisRecord {
    $data = Get-Content -LiteralPath $script:SecretsPath -Raw | ConvertFrom-Json
    $record = $data.accounts.'gmail-agent-02'
    if (-not $record -or $record.character -ne 'Aris Dalen') {
        throw 'Aris Dalen secret record was not found.'
    }
    if ($record.github.username -ne 'aris-dalen') {
        throw 'Aris Dalen GitHub username metadata is unexpected.'
    }
    return $record
}

function Save-TextFile {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines
    )
    $content = [string]::Join([Environment]::NewLine, $Lines)
    if ($Lines.Count -gt 0) {
        $content += [Environment]::NewLine
    }
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $parent
    }
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        if ([IO.File]::ReadAllText($Path) -ceq $content) {
            return
        }
        Copy-Item -LiteralPath $Path -Destination "$Path.bak-$(Get-Date -Format 'yyyyMMddHHmmssfff')"
    }
    [IO.File]::WriteAllText($Path, $content, [Text.UTF8Encoding]::new($false))
}

function Set-SshAlias {
    param([Parameter(Mandatory)][string]$PrivateKey)

    $block = @(
        'Host github-aris'
        '    HostName github.com'
        '    User git'
        "    IdentityFile `"$PrivateKey`""
        '    IdentitiesOnly yes'
        '    AddKeysToAgent yes'
    )

    if (Test-Path -LiteralPath $script:SshConfig -PathType Leaf) {
        $content = [IO.File]::ReadAllText($script:SshConfig)
        $pattern = '(?ms)^[ \t]*Host[ \t]+github-aris[ \t]*\r?$.*?(?=^[ \t]*(?:Host|Match)[ \t]+|\z)'
        $matches = [regex]::Matches($content, $pattern)
        if ($matches.Count -gt 1) {
            throw 'Multiple github-aris SSH host blocks exist.'
        }
        if ($matches.Count -eq 1) {
            $content = $content.Remove($matches[0].Index, $matches[0].Length).Insert($matches[0].Index, [string]::Join([Environment]::NewLine, $block))
        } else {
            if ($content.Length -gt 0 -and -not $content.EndsWith([Environment]::NewLine)) {
                $content += [Environment]::NewLine
            }
            $content += [Environment]::NewLine + [string]::Join([Environment]::NewLine, $block)
        }
    } else {
        $content = [string]::Join([Environment]::NewLine, $block)
    }
    Save-TextFile -Path $script:SshConfig -Lines @($content -split "`r?`n")
}

function Set-AgentConfig {
    $lines = if (Test-Path -LiteralPath $script:AgentConfig -PathType Leaf) {
        [IO.File]::ReadAllLines($script:AgentConfig)
    } else {
        @()
    }
    $lines = @($lines | Where-Object { $_ -ne 'allow-preset-passphrase' })
    $lines += 'allow-preset-passphrase'
    Save-TextFile -Path $script:AgentConfig -Lines $lines
}

function Preload-ArisGpg {
    param([Parameter(Mandatory)]$GpgKey)

    $passphrase = [string]$GpgKey.passphrase
    if ([string]::IsNullOrEmpty($passphrase)) {
        throw 'Aris GPG passphrase is missing.'
    }
    $keygrip = [string]$GpgKey.keygrip
    if ([string]::IsNullOrEmpty($keygrip)) {
        throw 'Aris GPG keygrip is missing.'
    }
    & $script:GpgConf --launch gpg-agent
    if ($LASTEXITCODE -ne 0) { throw 'Could not launch gpg-agent.' }

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $script:GpgPreset
    $startInfo.Arguments = "--preset $keygrip"
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.WorkingDirectory = 'C:\Program Files\Git\usr\bin'

    $process = New-Object System.Diagnostics.Process
    $bytes = $null
    try {
        $process.StartInfo = $startInfo
        if (-not $process.Start()) { throw 'Could not start gpg-preset-passphrase.' }
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($passphrase)
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $process.StandardInput.BaseStream.WriteByte(10)
        $process.StandardInput.BaseStream.Flush()
        $process.StandardInput.Close()
        $process.WaitForExit()
        $null = $outTask.GetAwaiter().GetResult()
        $err = $errTask.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) { throw "GPG passphrase preload failed: $err" }
    } finally {
        if ($null -ne $process) { $process.Dispose() }
        if ($null -ne $bytes) { [Array]::Clear($bytes, 0, $bytes.Length) }
        $passphrase = $null
        $bytes = $null
    }
}

function Add-ArisSshKey {
    param([Parameter(Mandatory)]$SshKey)

    $passphrase = [string]$SshKey.passphrase
    if ([string]::IsNullOrEmpty($passphrase)) {
        throw 'Aris SSH passphrase is missing.'
    }
    $askpassId = [Guid]::NewGuid().ToString('N')
    $askpassCmd = Join-Path $env:TEMP ("aris-ssh-askpass-$askpassId.cmd")
    $askpassPs1 = Join-Path $env:TEMP ("aris-ssh-askpass-$askpassId.ps1")
    $wrapper = "@echo off`r`npowershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$askpassPs1`"`r`n"
    $askpass = @'
$ErrorActionPreference = 'Stop'
$data = Get-Content -LiteralPath 'C:\Users\Doc\_grynibor-secrets\gmail-coworkers-secrets.json' -Raw | ConvertFrom-Json
$value = [string]$data.accounts.'gmail-agent-02'.github.ssh_authentication_key.passphrase
[Console]::Out.Write($value)
'@
    try {
        [IO.File]::WriteAllText($askpassPs1, $askpass, [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText($askpassCmd, $wrapper, [Text.UTF8Encoding]::new($false))
        $oldAskpass = $env:SSH_ASKPASS
        $oldRequire = $env:SSH_ASKPASS_REQUIRE
        $oldDisplay = $env:DISPLAY
        $env:SSH_ASKPASS = $askpassCmd
        $env:SSH_ASKPASS_REQUIRE = 'force'
        $env:DISPLAY = 'aris-local'
        try {
            & ssh-add.exe ([string]$SshKey.private_key_file) 2>&1
            if ($LASTEXITCODE -ne 0) { throw 'Could not load the encrypted Aris SSH key.' }
        } finally {
            $env:SSH_ASKPASS = $oldAskpass
            $env:SSH_ASKPASS_REQUIRE = $oldRequire
            $env:DISPLAY = $oldDisplay
        }
    } finally {
        foreach ($path in @($askpassCmd, $askpassPs1)) {
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
        }
        $passphrase = $null
    }
}

$account = Get-ArisRecord
$ssh = $account.github.ssh_authentication_key
$gpgKey = $account.github.gpg_signing_key

foreach ($path in @($ssh.private_key_file, $ssh.public_key_file, $gpgKey.keyring_path)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required Aris key path is missing: $path"
    }
}

if ($Mode -eq 'PreCommit') {
    Preload-ArisGpg -GpgKey $gpgKey
    return
}

Set-SshAlias -PrivateKey ([string]$ssh.private_key_file)
Set-AgentConfig

$git = (Get-Command git.exe -ErrorAction Stop).Source
& $git -C $script:RepoRoot config --local user.name 'Aris Dalen'
if ($LASTEXITCODE -ne 0) { throw 'Could not set Aris Git user name.' }
& $git -C $script:RepoRoot config --local user.email ([string]$gpgKey.user_id)
if ($LASTEXITCODE -ne 0) { throw 'Could not set Aris Git user email.' }
& $git -C $script:RepoRoot config --local commit.gpgsign true
& $git -C $script:RepoRoot config --local gpg.format openpgp
& $git -C $script:RepoRoot config --local gpg.program (Join-Path $script:RepoRoot 'gpg-wrapper.cmd')
& $git -C $script:RepoRoot config --local user.signingkey ([string]$gpgKey.fingerprint)

$origin = & $git -C $script:RepoRoot remote get-url origin 2>$null
if ($LASTEXITCODE -eq 0 -and $origin -ne $script:ExpectedOrigin) {
    throw "Unexpected origin '$origin'; refusing to replace it."
}
if ($LASTEXITCODE -ne 0) {
    & $git -C $script:RepoRoot remote add origin $script:ExpectedOrigin
    if ($LASTEXITCODE -ne 0) { throw 'Could not add the Aris origin.' }
}

$hooksPath = (& $git -C $script:RepoRoot rev-parse --git-path hooks).Trim()
if (-not [IO.Path]::IsPathRooted($hooksPath)) {
    $hooksPath = Join-Path $script:RepoRoot $hooksPath
}
$hookPath = Join-Path $hooksPath 'pre-commit'
$hook = @'
#!/bin/sh
repo_root=$(git rev-parse --show-toplevel) || exit 1
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$repo_root/setup-aris-auth.ps1" -Mode PreCommit
exit $?
'@
Save-TextFile -Path $hookPath -Lines @($hook -split "`r?`n")

$sshKeygenOutput = @(& $script:SshKeygen -lf ([string]$ssh.public_key_file) -E sha256 2>&1)
if ($LASTEXITCODE -ne 0) { throw 'Could not read the Aris SSH public key.' }
$sshMatch = [regex]::Match(($sshKeygenOutput -join ' '), 'SHA256:[A-Za-z0-9+/=]+')
if (-not $sshMatch.Success -or $sshMatch.Value -ne ([string]$ssh.fingerprint)) { throw 'Aris SSH fingerprint mismatch.' }

$agentService = Get-Service -Name ssh-agent -ErrorAction SilentlyContinue
if ($null -eq $agentService) {
    throw 'The Windows OpenSSH Agent service is unavailable.'
}
if ($agentService.Status -ne 'Running') {
    throw 'The Windows OpenSSH Agent is stopped; run elevated setup or start it first.'
}
Add-ArisSshKey -SshKey $ssh
Preload-ArisGpg -GpgKey $gpgKey

$testDir = Join-Path $env:TEMP ("aris-gpg-" + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $testDir
$data = Join-Path $testDir 'probe.txt'
$sig = "$data.asc"
try {
    [IO.File]::WriteAllText($data, 'Aris prompt-free GPG probe.', [Text.ASCIIEncoding]::new())
    & $script:GpgExe --batch --pinentry-mode error --local-user ([string]$gpgKey.fingerprint) --detach-sign --output $sig $data 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'Aris GPG signing probe failed.' }
    & $script:GpgExe --batch --verify $sig $data 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'Aris GPG signature verification failed.' }
} finally {
    Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output 'Aris Dalen local Git, SSH, GPG, and pre-commit settings are configured and verified.'
