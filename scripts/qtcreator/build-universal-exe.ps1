# Bundle the two MSIs produced by build-arch.bat for local Release builds.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$version = (Get-Content -LiteralPath (Join-Path $root 'app/version.txt') -Raw).Trim()
$installer = New-Object -ComObject WindowsInstaller.Installer

try {
    foreach ($arch in 'x64', 'arm64') {
        $msi = Join-Path $root "build/build-$arch-release/Moonlight.msi"
        if (-not (Test-Path -LiteralPath $msi -PathType Leaf)) {
            throw "Missing $msi. Run the $arch Release build tool first."
        }
        $database = $installer.OpenDatabase($msi, 0)
        $view = $database.OpenView('SELECT `Value` FROM `Property` WHERE `Property` = ''ProductVersion''')
        try {
            $view.Execute()
            $record = $view.Fetch()
            $msiVersion = [string] $record.StringData(1)
            $template = [string] $database.SummaryInformation(0).Property(7)
            if ($msiVersion -ne $version -or ($template -split ';', 2)[0] -ine $arch) {
                throw "$msi reports version $msiVersion and template $template. Rebuild it with the $arch kit for version $version."
            }
            Write-Host "Using $arch MSI $msiVersion at $msi"
        }
        finally {
            $view.Close()
        }
    }
}
finally {
    [void] [Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer)
}

Push-Location -LiteralPath $root
try {
    # The menu tool labels the bundle with the version in app/version.txt.
    $env:CI_VERSION = $null
    & cmd.exe /d /c scripts\generate-bundle.bat release
    if ($LASTEXITCODE -ne 0) { throw "The bundle build exited with code $LASTEXITCODE." }
    $bundle = Join-Path $root "build/installer-release/MoonlightSetup-$version.exe"
    if (-not (Test-Path -LiteralPath $bundle -PathType Leaf)) { throw "The bundle build did not produce $bundle." }
    Write-Host "Created $bundle"
}
finally {
    Pop-Location
}
