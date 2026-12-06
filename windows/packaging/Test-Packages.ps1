#Requires -Version 7.3
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Zip,
    [Parameter(Mandatory)] [string] $Setup,
    [Parameter(Mandatory)] [string] $AppExe,
    [Parameter(Mandatory)] [string] $ProductId,
    [Parameter(Mandatory)] [string] $ProductName,
    [Parameter(Mandatory)] [string] $Diagnostics
)

$ErrorActionPreference = 'Stop'

function Invoke-LaunchSmoke([string] $Executable, [string] $Label) {
    $process = Start-Process -FilePath $Executable -ArgumentList '--smoke-test' `
        -PassThru -WorkingDirectory (Split-Path -Parent $Executable) `
        -RedirectStandardOutput (Join-Path $Diagnostics "$Label.stdout.log") `
        -RedirectStandardError (Join-Path $Diagnostics "$Label.stderr.log")
    try {
        if (!$process.WaitForExit(30000)) {
            $process.Kill($true)
            throw "$Label smoke did not exit within 30 seconds."
        }
        if ($process.ExitCode -ne 0) {
            throw "$Label smoke exited with code $($process.ExitCode)."
        }
        Write-Host "$Label smoke exited successfully."
    } finally {
        $process.Dispose()
    }
}

function Invoke-Installer([string] $Executable, [string] $LogName) {
    $log = Join-Path $Diagnostics $LogName
    $process = Start-Process -FilePath $Executable -Wait -PassThru `
        -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=`"$log`""
    try {
        if ($process.ExitCode -ne 0) { throw "$Executable exited with code $($process.ExitCode). See $log." }
    } finally {
        $process.Dispose()
    }
}

$portable = Join-Path (Split-Path -Parent $Diagnostics) 'portable-smoke'
[System.IO.Compression.ZipFile]::ExtractToDirectory($Zip, $portable)
Invoke-LaunchSmoke (Join-Path $portable $AppExe) 'portable'

$installDir = Join-Path $env:LOCALAPPDATA "Programs\$ProductName"
$uninstallRoot = 'Software\Microsoft\Windows\CurrentVersion\Uninstall'
$userKey = "HKCU:\$uninstallRoot\${ProductId}_is1"
$machineKey = "HKLM:\$uninstallRoot\${ProductId}_is1"
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) "$ProductName.lnk"
$uninstaller = Join-Path $installDir 'unins000.exe'
foreach ($path in @($installDir, $userKey, $machineKey, $shortcut)) {
    if (Test-Path -LiteralPath $path) { throw "Smoke requires a clean user profile. Found $path." }
}

try {
    Invoke-Installer $Setup 'installer.log'
    $registration = Get-ItemProperty -LiteralPath $userKey
    if ($registration.InstallLocation.TrimEnd('\') -ne $installDir) {
        throw "Unexpected per-user install path: $($registration.InstallLocation)"
    }
    if ((Test-Path -LiteralPath $machineKey) -or !(Test-Path -LiteralPath $shortcut -PathType Leaf)) {
        throw 'Expected a per-user Start menu shortcut and no HKLM uninstall entry.'
    }
    Invoke-LaunchSmoke (Join-Path $installDir $AppExe) 'installed'
} finally {
    if (Test-Path -LiteralPath $uninstaller -PathType Leaf) {
        Invoke-Installer $uninstaller 'uninstaller.log'
    }
}

foreach ($path in @($installDir, $userKey, $machineKey, $shortcut)) {
    if (Test-Path -LiteralPath $path) { throw "Uninstall left $path." }
}
Write-Host 'Per-user installation and removal passed.'
