param(
    [string]$SdkPath,
    [switch]$Report,
    [switch]$BuildOnly
)

$ErrorActionPreference = 'Stop'
$oldHome = $env:CANGJIE_HOME
$oldPath = $env:Path
Push-Location -LiteralPath $PSScriptRoot
try {
    if (!$SdkPath -and (Test-Path -LiteralPath '.vscode/settings.json')) {
        $settings = Get-Content -LiteralPath '.vscode/settings.json' -Raw -Encoding UTF8 | ConvertFrom-Json
        $configured = $settings.'CangjieSdkPath.CJNativeBackend'
        if ($configured -and (Test-Path -LiteralPath $configured)) { $SdkPath = $configured }
    }
    if (!$SdkPath) { $SdkPath = $env:CANGJIE_HOME }
    if (!$SdkPath -or !(Test-Path -LiteralPath (Join-Path $SdkPath 'envsetup.ps1'))) {
        throw 'Specify the Cangjie 1.0.6 SDK directory with -SdkPath.'
    }
    . (Join-Path $SdkPath 'envsetup.ps1')
    $cjpm = Join-Path $env:CANGJIE_HOME 'tools/bin/cjpm.exe'
    $runtime = Join-Path $env:CANGJIE_HOME 'runtime/lib/windows_x86_64_cjnative'
    $libraries = @("$runtime/libcangjie-runtime.dll", "$runtime/libboundscheck.dll")
    $version = & $cjpm --version
    # Some Windows terminals cannot resolve the SDK runtime through PATH.
    if ($LASTEXITCODE -eq -1073741515) {
        $localTools = New-Item -ItemType Directory -Force -Path 'target/sdk-tools'
        Copy-Item -LiteralPath ($libraries + $cjpm) -Destination $localTools.FullName -Force
        $cjpm = Join-Path $localTools.FullName 'cjpm.exe'
        $version = & $cjpm --version
    }
    if ($LASTEXITCODE -ne 0 -or $version -notmatch '\b1\.0\.6\b') {
        throw "Cangjie 1.0.6 required. Check -SdkPath ($SdkPath)."
    }
    & $cjpm build
    if ($LASTEXITCODE -ne 0) { throw 'Cangjie build failed.' }
    $bin = Join-Path $PSScriptRoot 'target/release/bin'
    Copy-Item -LiteralPath $libraries -Destination $bin -Force
    if (!$BuildOnly) {
        if ($Report) { & "$bin/main.exe" --report } else { & "$bin/main.exe" }
        if ($LASTEXITCODE -ne 0) { throw "Program exited with code $LASTEXITCODE." }
    }
} finally {
    Pop-Location
    $env:CANGJIE_HOME = $oldHome
    $env:Path = $oldPath
}
