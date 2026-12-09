param(
    [string]$Version,
    [switch]$NonInteractive
)

$ErrorActionPreference = 'Stop'
$originalLocation = (Get-Location).ProviderPath
Set-Location $PSScriptRoot
try {

$isCi = $NonInteractive -or $env:GITHUB_ACTIONS -or $env:CI
$versionProps = @()
$packageVersion = $null
if (-not [string]::IsNullOrWhiteSpace($Version)) {
    # Tags may use underscore prerelease (0.0.24_rc1); NuGet SemVer requires hyphen (0.0.24-rc1).
    $packageVersion = $Version.Trim() -replace '_', '-'
    if ($packageVersion -notmatch '^(?<numeric>\d+(?:\.\d+){1,3})(?:-.+)?$') {
        Write-Host "Invalid package version '$packageVersion' (from input '$Version')."
        exit 1
    }
    $assemblyVersion = $Matches['numeric']
    Write-Host "Pack version override: input=$Version package=$packageVersion assembly=$assemblyVersion"
    $Version = $packageVersion
    $versionProps = @(
        "/p:Version=$packageVersion",
        "/p:PackageVersion=$packageVersion",
        "/p:AssemblyVersion=$assemblyVersion",
        "/p:FileVersion=$assemblyVersion"
    )
}

function Assert-LastExitCode {
    param([string]$Action)
    if ($LASTEXITCODE -ne 0) {
        Write-Host "$Action failed with exit code $LASTEXITCODE."
        exit $LASTEXITCODE
    }
}

Write-Host @"
███╗   ██╗██╗   ██╗ ██████╗ ███████╗████████╗
████╗  ██║██║   ██║██╔════╝ ██╔════╝╚══██╔══╝
██╔██╗ ██║██║   ██║██║  ███╗█████╗     ██║   
██║╚██╗██║██║   ██║██║   ██║██╔══╝     ██║   
██║ ╚████║╚██████╔╝╚██████╔╝███████╗   ██║   
╚═╝  ╚═══╝ ╚═════╝  ╚═════╝ ╚══════╝   ╚═╝   
"@

# Nuget pack

$projects = @(
    "..\src\MakeKits.Workshop.Abstractions"
)

foreach ($proj in $projects) {
    Push-Location $proj
    Write-Host "Processing $proj..."
    dotnet restore /p:Configuration=Release @versionProps
    Assert-LastExitCode "dotnet restore ($proj)"
    dotnet build -c Release --no-restore @versionProps
    Assert-LastExitCode "dotnet build ($proj)"
    dotnet pack -c Release --no-build -o ../../build/ @versionProps
    Assert-LastExitCode "dotnet pack ($proj)"
    Pop-Location
}

# Nuget tools publish

## Prepare makekits

$projects = @(
    "..\src\MakeKits.Cli"
)

foreach ($proj in $projects) {
    Push-Location $proj
    Write-Host "Processing $proj..."
    dotnet restore /p:Configuration=Release @versionProps
    Assert-LastExitCode "dotnet restore ($proj)"
    dotnet publish -c Release --no-restore @versionProps
    Assert-LastExitCode "dotnet publish ($proj)"
    Pop-Location
}

Remove-Item -Force ".\makekits.exe" -ErrorAction SilentlyContinue
Copy-Item -Force "..\src\MakeKits.Cli\bin\Release\publish\MakeKits.Cli.exe" ".\"
Rename-Item -Force ".\MakeKits.Cli.exe" "makekits.exe"

## Prepare templates

$templateGitIgnore = @"
*
!.gitignore
"@

### Pack template\webview.7z

Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Webview.Default\obj" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Webview.Default\bin" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Webview.Default\Resources" -ErrorAction SilentlyContinue
New-Item "..\template\MakeKits.Workshop.Webview.Default\Shared" -ItemType Directory -Force | Out-Null
Copy-Item "..\src\MakeKits.Workshop.Webview\*.cs" "..\template\MakeKits.Workshop.Webview.Default\Shared" -Force
(Get-Content "..\template\MakeKits.Workshop.Webview.Default\MakeKits.Workshop.Webview.Default.csproj") | Where-Object { $_.TrimStart() -notmatch '^<Import' } | Set-Content "..\template\MakeKits.Workshop.Webview.Default\MakeKits.Workshop.Webview.Default.csproj" -Encoding UTF8
$templateGitIgnore | Set-Content -LiteralPath "..\template\MakeKits.Workshop.Webview.Default\.gitignore"
& ".\bin\7z.exe" a ".\template\webview.7z" "..\template\MakeKits.Workshop.Webview.Default\*" -t7z -mx=5 -mf=BCJ2 -r -y
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Webview.Default\.gitignore" -Force
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Webview.Default\Shared" -Recurse -Force
git checkout -- "..\template\MakeKits.Workshop.Webview.Default\MakeKits.Workshop.Webview.Default.csproj"

### Pack template\webdbg.7z

Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Webview.Debugger\obj" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Webview.Debugger\bin" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Webview.Debugger\Resources" -ErrorAction SilentlyContinue
New-Item "..\template\MakeKits.Workshop.Webview.Debugger\Shared" -ItemType Directory -Force | Out-Null
Copy-Item "..\src\MakeKits.Workshop.Webview\*.cs" "..\template\MakeKits.Workshop.Webview.Debugger\Shared" -Force
$debuggerCsprojPath = "..\template\MakeKits.Workshop.Webview.Debugger\MakeKits.Workshop.Webview.Debugger.csproj"
$debuggerCsprojLines = Get-Content $debuggerCsprojPath | Where-Object { $_.TrimStart() -notmatch '^<Import' }
if (-not [string]::IsNullOrWhiteSpace($Version)) {
    $debuggerCsprojLines = $debuggerCsprojLines | ForEach-Object {
        $_ -replace 'Include="MakeKits\.Workshop\.Abstractions" Version="[^"]+"', "Include=`"MakeKits.Workshop.Abstractions`" Version=`"$Version`""
    }
}
$debuggerCsprojLines | Set-Content $debuggerCsprojPath -Encoding UTF8
$templateGitIgnore | Set-Content -LiteralPath "..\template\MakeKits.Workshop.Webview.Debugger\.gitignore"
& ".\bin\7z.exe" a ".\template\webdbg.7z" "..\template\MakeKits.Workshop.Webview.Debugger\*" -t7z -mx=5 -mf=BCJ2 -r -y
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Webview.Debugger\.gitignore" -Force
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Webview.Debugger\Shared" -Recurse -Force
git checkout -- $debuggerCsprojPath

### Build MakeKits.Workshop.Webview.Debugger.dll

$debuggerProject = "..\template\MakeKits.Workshop.Webview.Debugger\MakeKits.Workshop.Webview.Debugger.csproj"
$debuggerOut = ".\obj\webview-debugger"
Remove-Item -Recurse -Force $debuggerOut -ErrorAction SilentlyContinue
Write-Host "Building MakeKits.Workshop.Webview.Debugger..."
# Keep the shared-project Import; only align Abstractions package version with the pack override.
if (-not [string]::IsNullOrWhiteSpace($Version)) {
    $debuggerBuildLines = Get-Content $debuggerProject | ForEach-Object {
        $_ -replace 'Include="MakeKits\.Workshop\.Abstractions" Version="[^"]+"', "Include=`"MakeKits.Workshop.Abstractions`" Version=`"$Version`""
    }
    $debuggerBuildLines | Set-Content $debuggerProject -Encoding UTF8
}
try {
    # Prefer RestoreAdditionalProjectSources over --source: on CI/Windows, a bare
    # https:// nuget URL passed to --source can be treated as a relative local path (NU1301).
    dotnet restore $debuggerProject `
        /p:Configuration=Release `
        "/p:RestoreAdditionalProjectSources=$PSScriptRoot" `
        @versionProps
    if ($LASTEXITCODE -ne 0) { throw "Failed to restore MakeKits.Workshop.Webview.Debugger." }
    dotnet build $debuggerProject -c Release --no-restore -o $debuggerOut @versionProps
    if ($LASTEXITCODE -ne 0) { throw "Failed to build MakeKits.Workshop.Webview.Debugger." }
    Copy-Item -Force (Join-Path $debuggerOut "MakeKits.Workshop.Webview.Debugger.dll") ".\MakeKits.Workshop.Webview.Debugger.dll"
}
finally {
    if (-not [string]::IsNullOrWhiteSpace($Version)) {
        git checkout -- $debuggerProject
    }
}
Remove-Item -Recurse -Force $debuggerOut -ErrorAction SilentlyContinue
Write-Host "Output: $PSScriptRoot\MakeKits.Workshop.Webview.Debugger.dll"

### Pack template\executable.7z

Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Executable.Default\obj" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Executable.Default\bin" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Executable.Default\Resources" -ErrorAction SilentlyContinue
New-Item "..\template\MakeKits.Workshop.Executable.Default\Shared" -ItemType Directory -Force | Out-Null
Copy-Item "..\src\MakeKits.Workshop.Executable\*.cs" "..\template\MakeKits.Workshop.Executable.Default\Shared" -Force
(Get-Content "..\template\MakeKits.Workshop.Executable.Default\MakeKits.Workshop.Executable.Default.csproj") | Where-Object { $_.TrimStart() -notmatch '^<Import' } | Set-Content "..\template\MakeKits.Workshop.Executable.Default\MakeKits.Workshop.Executable.Default.csproj" -Encoding UTF8
$templateGitIgnore | Set-Content -LiteralPath "..\template\MakeKits.Workshop.Executable.Default\.gitignore"
& ".\bin\7z.exe" a ".\template\executable.7z" "..\template\MakeKits.Workshop.Executable.Default\*" -t7z -mx=5 -mf=BCJ2 -r -y
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Executable.Default\.gitignore" -Force
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Executable.Default\Shared" -Recurse -Force
git checkout -- "..\template\MakeKits.Workshop.Executable.Default\MakeKits.Workshop.Executable.Default.csproj"

### Pack template\console.7z

Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Console.Default\obj" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Console.Default\bin" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "..\template\MakeKits.Workshop.Console.Default\Resources" -ErrorAction SilentlyContinue
New-Item "..\template\MakeKits.Workshop.Console.Default\Shared" -ItemType Directory -Force | Out-Null
Copy-Item "..\src\MakeKits.Workshop.Executable\*.cs" "..\template\MakeKits.Workshop.Console.Default\Shared" -Force
(Get-Content "..\template\MakeKits.Workshop.Console.Default\MakeKits.Workshop.Console.Default.csproj") | Where-Object { $_.TrimStart() -notmatch '^<Import' } | Set-Content "..\template\MakeKits.Workshop.Console.Default\MakeKits.Workshop.Console.Default.csproj" -Encoding UTF8
$templateGitIgnore | Set-Content -LiteralPath "..\template\MakeKits.Workshop.Console.Default\.gitignore"
& ".\bin\7z.exe" a ".\template\console.7z" "..\template\MakeKits.Workshop.Console.Default\*" -t7z -mx=5 -mf=BCJ2 -r -y
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Console.Default\.gitignore" -Force
Remove-Item -LiteralPath "..\template\MakeKits.Workshop.Console.Default\Shared" -Recurse -Force
git checkout -- "..\template\MakeKits.Workshop.Console.Default\MakeKits.Workshop.Console.Default.csproj"

## Pack nuget tools

if (-not [string]::IsNullOrWhiteSpace($Version)) {
    & ".\bin\nuget.exe" pack nuget.nuspec -Version $Version
}
else {
    & ".\bin\nuget.exe" pack nuget.nuspec
}
Assert-LastExitCode "nuget pack (MakeKits.Tools)"

Write-Host "`nPacked packages:"
Get-ChildItem -Path . -Filter *.nupkg -File | ForEach-Object { Write-Host " - $($_.Name)" }
Get-ChildItem -Path . -Filter *.snupkg -File | ForEach-Object { Write-Host " - $($_.Name)" }

if (-not $isCi) {
    Write-Host "`nPress any key to exit..."
    [void][System.Console]::ReadKey($true)
}

}
finally {
    Set-Location -LiteralPath $originalLocation
}
