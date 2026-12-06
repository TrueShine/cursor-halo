#Requires -Version 7.3
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $SourceRoot,
    [Parameter(Mandatory)] [ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+$')] [string] $Version,
    [Parameter(Mandatory)] [string] $OutputRoot,
    [switch] $AllowFixture
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$SourceRoot = (Resolve-Path -LiteralPath $SourceRoot).Path
$app = Join-Path $SourceRoot 'windows/CursorHalo.Windows/CursorHalo.Windows.csproj'
$tests = Join-Path $SourceRoot 'windows/CursorHalo.Windows.Tests/CursorHalo.Windows.Tests.csproj'
$hasApp = Test-Path -LiteralPath $app -PathType Leaf
$hasTests = Test-Path -LiteralPath $tests -PathType Leaf
$appExe = 'CursorHalo.Windows.exe'
$productName = 'Cursor Halo'
$productId = 'com.trueshine.cursorhalo.windows'
$fileStem = "CursorHalo-$Version-windows-x64"
$mode = 'app'
if (!$hasApp -or !$hasTests) {
    if (!$AllowFixture -or $hasApp -or $hasTests) {
        throw "Expected both Windows projects. App: $app ($hasApp). Tests: $tests ($hasTests)."
    }
    $mode = 'fixture'
    $app = Join-Path $PSScriptRoot 'fixture/CursorHalo.PackagingFixture.csproj'
    $appExe = 'CursorHalo.PackagingFixture.exe'
    $productName = 'Cursor Halo Packaging Fixture'
    $productId = 'com.trueshine.cursorhalo.packaging-fixture'
    $fileStem = "CursorHalo-Fixture-$Version-windows-x64"
}

if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'X64' -or
    [System.Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'X64') {
    throw 'Run packaging with x64 PowerShell on x64 Windows.'
}

$output = (New-Item -Path $OutputRoot -ItemType Directory).FullName
$diagnostics = (New-Item -Path (Join-Path $output 'diagnostics') -ItemType Directory).FullName
$dist = (New-Item -Path (Join-Path $output 'dist') -ItemType Directory).FullName
$publish = Join-Path $output 'publish'
$exe = Join-Path $publish $appExe
$zip = Join-Path $dist "$fileStem.zip"
$setup = Join-Path $dist "$fileStem-setup.exe"
$manifest = Join-Path $dist "$fileStem.sha256"

$tool = Get-Command ISCC.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$compiler = if ($tool) { $tool.Source } else { Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6/ISCC.exe' }
if (!(Test-Path -LiteralPath $compiler -PathType Leaf)) {
    throw 'Inno Setup ISCC.exe is required. Use the tool included in windows-2025 or put the existing compiler on PATH.'
}

# Select .NET 10 even when the runner image includes a newer major SDK.
'{"sdk":{"version":"10.0.100","rollForward":"latestFeature","allowPrerelease":false}}' |
    Set-Content -LiteralPath (Join-Path $output 'global.json')
$sourceSha = git -C $SourceRoot rev-parse HEAD
$os = Get-CimInstance -ClassName Win32_OperatingSystem
Push-Location -LiteralPath $output
try {
    $sdk = dotnet --version
    if ($sdk -notmatch '^10\.0\.\d+$') { throw "Expected a .NET 10 SDK, found $sdk." }
    $runtimes = dotnet --list-runtimes
    if (!($runtimes -match '^Microsoft\.WindowsDesktop\.App 10\.0\.\d+ ')) {
        throw 'The build host is missing the .NET 10 Windows Desktop Runtime.'
    }
    $kit = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/bin'
    $kitVersions = @(Get-ChildItem -LiteralPath $kit -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'x64/signtool.exe') } |
        Select-Object -ExpandProperty Name)
    @(
        "Mode: $mode"
        "Source SHA: $sourceSha"
        "Workflow SHA: $env:GITHUB_WORKFLOW_SHA"
        "Host: $($os.Caption) build $($os.BuildNumber)"
        "Runner image: $env:ImageVersion"
        "SDK: $sdk"
        "Windows SDK versions with x64 SignTool: $($kitVersions -join ', ')"
        "Inno Setup: $((Get-Item -LiteralPath $compiler).VersionInfo.FileVersion) ($compiler)"
        $runtimes
    ) | Tee-Object -FilePath (Join-Path $diagnostics 'environment.txt')

    $publishProperties = @('-p:SelfContained=true', '-p:PublishSingleFile=false', '-p:PublishTrimmed=false', "-p:Version=$Version")
    dotnet restore $app --runtime win-x64 @publishProperties
    dotnet build $app --configuration Release --runtime win-x64 --no-restore @publishProperties
    if ($mode -eq 'app') {
        dotnet restore $tests
        dotnet build $tests --configuration Release --no-restore
        dotnet test $tests --configuration Release --no-build --no-restore `
            --logger 'trx;LogFileName=windows-tests.trx' --results-directory $diagnostics
        [xml] $trx = Get-Content -LiteralPath (Join-Path $diagnostics 'windows-tests.trx') -Raw
        if ([int] $trx.TestRun.ResultSummary.Counters.passed -lt 1) {
            throw 'The Windows test project reported zero passing tests.'
        }
    } else {
        Write-Host 'Windows app projects are absent. Testing the installer with the WPF fixture only.'
    }
    dotnet publish $app --configuration Release --runtime win-x64 --no-build --no-restore `
        --output $publish @publishProperties
} finally {
    Pop-Location
}

foreach ($required in @($exe, (Join-Path $publish 'coreclr.dll'), (Join-Path $publish 'wpfgfx_cor3.dll'))) {
    if (!(Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "Missing self-contained publish file: $required"
    }
}

[System.IO.Compression.ZipFile]::CreateFromDirectory($publish, $zip)
$setupName = [System.IO.Path]::GetFileNameWithoutExtension($setup)
& $compiler (Join-Path $PSScriptRoot 'CursorHalo.iss') "/DProductId=$productId" `
    "/DProductName=$productName" "/DProductVersion=$Version" "/DAppExe=$appExe" `
    "/DPublishPath=$publish" "/DOutputPath=$dist" "/DSetupName=$setupName"

$checksums = foreach ($file in @($zip, $setup)) {
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $([System.IO.Path]::GetFileName($file))"
}
$checksums | Set-Content -LiteralPath $manifest -Encoding ascii

$signatureSummary = foreach ($file in @($exe, $setup)) {
    "$([System.IO.Path]::GetFileName($file)): $((Get-AuthenticodeSignature -FilePath $file).Status)"
}
$signatureSummary | Tee-Object -FilePath (Join-Path $diagnostics 'authenticode.txt')

& (Join-Path $PSScriptRoot 'Test-Packages.ps1') -Zip $zip -Setup $setup -AppExe $appExe `
    -ProductId $productId -ProductName $productName -Diagnostics $diagnostics

if ($env:GITHUB_OUTPUT) { "mode=$mode" >> $env:GITHUB_OUTPUT }
if ($env:GITHUB_STEP_SUMMARY) {
    $scope = if ($mode -eq 'app') { 'Cursor Halo app and unit tests' } else { 'WPF packaging fixture only. App projects absent.' }
    @(
        "### Windows package smoke passed"
        ""
        "- Scope: $scope"
        "- Host: $($os.Caption) build $($os.BuildNumber), image $env:ImageVersion, x64"
        "- Source commit: $sourceSha"
        "- Workflow commit: $env:GITHUB_WORKFLOW_SHA"
        "- Portable ZIP launch and per-user install, launch, and uninstall completed."
        "- Authenticode: $($signatureSummary -join '; ')"
    ) >> $env:GITHUB_STEP_SUMMARY
}
