<#
.SYNOPSIS
Builds the universal WiX EXE from two archived, versioned Moonlight MSIs.

.EXAMPLE
powershell -NoProfile -File scripts\package-versioned-bundle.ps1 -Version 7.1.1.11 -X64Msi MoonlightSetup-x64-7.1.1.11.msi -Arm64Msi MoonlightSetup-arm64-7.1.1.11.msi
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^\d+\.\d+\.\d+\.\d+$')]
    [string] $Version,

    [Parameter(Mandatory = $true)]
    [string] $X64Msi,

    [Parameter(Mandatory = $true)]
    [string] $Arm64Msi,

    [string] $OutputDirectory,

    [string] $VisualStudioRoot = 'C:\Program Files\Microsoft Visual Studio\18\Community'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Read-MsiInput {
    param([string] $Path, [string] $Architecture)

    $fullPath = (Resolve-Path -LiteralPath $Path).Path
    $manifest = Get-Content -LiteralPath "$fullPath.json" -Raw | ConvertFrom-Json
    if ($manifest.version -cne $Version -or $manifest.msiProperties.ProductVersion -cne $Version -or
        $manifest.build.architecture -cne $Architecture -or $manifest.build.configuration -cne 'release' -or
        $manifest.source.trackedClean -ne $true) {
        throw "Expected a clean $Architecture release MSI for $Version ($fullPath)"
    }
    if ((Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash -ine $manifest.msiSha256) {
        throw "MSI does not match its manifest: $fullPath"
    }
    [pscustomobject]@{ Path = $fullPath; Manifest = $manifest }
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$archiveDirectory = $root
if ($OutputDirectory) {
    $archiveDirectory = (Resolve-Path -LiteralPath $OutputDirectory).Path
    if (-not (Test-Path -LiteralPath $archiveDirectory -PathType Container)) {
        throw "OutputDirectory must be an existing directory: $archiveDirectory"
    }
}
$workRoot = Join-Path $archiveDirectory "build/installer-exe-$Version"
$exeName = "MoonlightSetup-$Version.exe"
$archivePath = Join-Path $archiveDirectory $exeName
$manifestPath = "$archivePath.json"
foreach ($path in $workRoot, $archivePath, $manifestPath) {
    if (Test-Path -LiteralPath $path) { throw "Refusing to overwrite an existing path: $path" }
}

$x64 = Read-MsiInput $X64Msi 'x64'
$arm64 = Read-MsiInput $Arm64Msi 'arm64'
if ($x64.Manifest.msiProperties.UpgradeCode -ine $arm64.Manifest.msiProperties.UpgradeCode -or
    $x64.Manifest.msiProperties.ProductCode -ieq $arm64.Manifest.msiProperties.ProductCode) {
    throw 'MSI inputs must share an upgrade family and have distinct product codes.'
}

# Documentation and packaging scripts may differ between the two source commits.
$productPaths = @('app', 'AntiHooking', 'moonlight-common-c', 'qmdnsengine', 'globaldefs.pri',
                  'moonlight-qt.pro', 'setup-deps.ps1', 'scripts/Moonlight Safe Startup.cmd', 'wix/Moonlight')
$x64Revision = $x64.Manifest.source.revision
$arm64Revision = $arm64.Manifest.source.revision
& git -C $root diff --quiet $x64Revision $arm64Revision -- @productPaths
if ($LASTEXITCODE -ne 0) { throw 'MSI source revisions do not have matching application and MSI sources.' }

$msbuild = Join-Path $VisualStudioRoot 'MSBuild\Current\Bin\MSBuild.exe'
$project = Join-Path $root 'wix\MoonlightSetup\MoonlightSetup.wixproj'
foreach ($architecture in 'x64', 'arm64') {
    $inputPath = if ($architecture -eq 'x64') { $x64.Path } else { $arm64.Path }
    $stage = New-Item -ItemType Directory -Path (Join-Path $workRoot "build-$architecture-release")
    Copy-Item -LiteralPath $inputPath -Destination (Join-Path $stage.FullName 'Moonlight.msi')
}
$output = Join-Path $workRoot 'output'
$obj = Join-Path $workRoot 'obj'
$msbuildArgs = @('-Restore', $project, '/p:Configuration=release', '/p:Platform=x86', '/p:SignOutput=false',
                 "/p:OutputPath=$output/", "/p:IntermediateOutputPath=$obj/", "/p:MSBuildProjectExtensionsPath=$obj/")

$savedEnvironment = @{}
foreach ($name in 'BUILD_ROOT', 'BUILD_CONFIG', 'VERSION') {
    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    $env:BUILD_ROOT = $workRoot
    $env:BUILD_CONFIG = 'release'
    [Environment]::SetEnvironmentVariable('VERSION', $null, 'Process')
    & $msbuild @msbuildArgs
    if ($LASTEXITCODE -ne 0) { throw "Bundle MSBuild failed with exit code $LASTEXITCODE." }
}
finally {
    foreach ($name in $savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
    }
}

$builtExe = Join-Path $output 'MoonlightSetup.exe'
$exeVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($builtExe).ProductVersion
if ($exeVersion -cne $Version) { throw "Bundle ProductVersion is '$exeVersion'; expected $Version." }

[IO.File]::Copy($builtExe, $archivePath, $false)
$record = [ordered]@{
    version = $Version
    exeFile = $exeName
    exeSha256 = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    packages = [ordered]@{ x64 = $x64.Manifest; arm64 = $arm64.Manifest }
}
$manifestStream = [IO.File]::Open($manifestPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
try {
    $json = ($record | ConvertTo-Json -Depth 12) + [Environment]::NewLine
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $manifestStream.Write($bytes, 0, $bytes.Length)
}
finally {
    $manifestStream.Dispose()
}
Write-Host "Created $archivePath"
Write-Host "Created $manifestPath"
