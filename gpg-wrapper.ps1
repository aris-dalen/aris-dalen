$ErrorActionPreference = 'Stop'
$gpg = 'C:\Program Files\Git\usr\bin\gpg.exe'
$secretPath = 'C:\Users\Doc\_grynibor-secrets\gmail-coworkers-secrets.json'
$data = Get-Content -LiteralPath $secretPath -Raw | ConvertFrom-Json
$passphrase = [string]$data.accounts.'gmail-agent-02'.github.gpg_signing_key.passphrase
if ([string]::IsNullOrEmpty($passphrase)) {
    throw 'Aris GPG passphrase is missing.'
}

$arguments = @('--batch', '--pinentry-mode', 'loopback', '--passphrase-fd', '0') + @($args)
$startInfo = New-Object System.Diagnostics.ProcessStartInfo
$startInfo.FileName = $gpg
$startInfo.Arguments = $null
$startInfo.UseShellExecute = $false
$startInfo.CreateNoWindow = $true
$startInfo.RedirectStandardInput = $true
$startInfo.RedirectStandardOutput = $true
$startInfo.RedirectStandardError = $true
$startInfo.WorkingDirectory = (Split-Path -Parent $gpg)
$quoteArgument = {
    param([string]$value)
    if ($value -match '^[A-Za-z0-9_./:\\+=@%-]+$') {
        return $value
    }
    return '"' + ($value.Replace('\', '\\').Replace('"', '\"')) + '"'
}
$startInfo.Arguments = [string]::Join(' ', @($arguments | ForEach-Object { & $quoteArgument $_ }))
$process = New-Object System.Diagnostics.Process
$bytes = $null
try {
    $process.StartInfo = $startInfo
    if (-not $process.Start()) { throw 'Could not start GPG.' }
    $outTask = $process.StandardOutput.ReadToEndAsync()
    $errTask = $process.StandardError.ReadToEndAsync()
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($passphrase)
    $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $process.StandardInput.BaseStream.WriteByte(10)
    $process.StandardInput.BaseStream.Flush()
    $process.StandardInput.Close()
    $process.WaitForExit()
    $output = $outTask.GetAwaiter().GetResult()
    $errorOutput = $errTask.GetAwaiter().GetResult()
    if (-not [string]::IsNullOrEmpty($output)) { [Console]::Out.Write($output) }
    if (-not [string]::IsNullOrEmpty($errorOutput)) { [Console]::Error.Write($errorOutput) }
    exit $process.ExitCode
} finally {
    $process.Dispose()
    if ($null -ne $bytes) { [Array]::Clear($bytes, 0, $bytes.Length) }
    $passphrase = $null
    $bytes = $null
}
