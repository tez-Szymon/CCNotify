param(
    [ValidateSet("win-x64", "win-arm64")]
    [string]$Runtime = "win-x64",
    [string]$Configuration = "Release",
    [switch]$SkipInstaller,
    [switch]$SkipPortable
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$output = Join-Path $root "dist/windows-$Runtime"
$dist = Join-Path $root "dist"
$projectPath = Join-Path $root "Windows/CCNotify/CCNotify.csproj"
[xml]$project = Get-Content $projectPath
$version = $project.Project.PropertyGroup.Version | Select-Object -First 1

if ([string]::IsNullOrWhiteSpace($version)) {
    throw "CCNotify.csproj does not define a Version."
}

if (Test-Path $output) { Remove-Item $output -Recurse -Force }
New-Item -ItemType Directory -Path $dist -Force | Out-Null

dotnet run --project (Join-Path $root "Windows/CCNotify.Core.Tests/CCNotify.Core.Tests.csproj") -c $Configuration
dotnet publish $projectPath `
    -c $Configuration `
    -r $Runtime `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:EnableCompressionInSingleFile=true `
    -p:DebugType=None `
    -p:DebugSymbols=false `
    -o $output

if (-not $SkipPortable) {
    $archive = Join-Path $root "dist/CCNotify-$Runtime.zip"
    if (Test-Path $archive) { Remove-Item $archive }
    Compress-Archive -Path (Join-Path $output "*") -DestinationPath $archive
    Write-Host "Built $archive"
}

if (-not $SkipInstaller) {
    $isccCommand = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    $iscc = if ($isccCommand) {
        $isccCommand.Source
    } else {
        @(
            (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6/ISCC.exe"),
            (Join-Path $env:ProgramFiles "Inno Setup 6/ISCC.exe"),
            (Join-Path $env:LOCALAPPDATA "Programs/Inno Setup 6/ISCC.exe")
        ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    }

    if (-not $iscc) {
        throw "Inno Setup 6.3 or newer was not found. Install it with 'winget install JRSoftware.InnoSetup', or pass -SkipInstaller to build only the portable zip."
    }

    $architecture = if ($Runtime -eq "win-arm64") { "arm64" } else { "x64compatible" }
    $installerName = "CCNotify-$version-$Runtime-Setup"
    & $iscc `
        "/DAppVersion=$version" `
        "/DAppRuntime=$Runtime" `
        "/DAppArchitecture=$architecture" `
        "/DPublishDir=$output" `
        "/O$dist" `
        "/F$installerName" `
        (Join-Path $root "installer/CCNotify.iss")

    if ($LASTEXITCODE -ne 0) {
        throw "Inno Setup failed with exit code $LASTEXITCODE."
    }

    Write-Host "Built $(Join-Path $dist "$installerName.exe")"
}
