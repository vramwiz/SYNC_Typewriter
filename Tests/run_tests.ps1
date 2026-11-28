param(
    [string]$PluginPath = 'C:\ProgramData\aviutl2\Plugin\SYNC_Typewriter\SYNC_Typewriter.auf2',
    [string]$OutputDirectory,
    [switch]$Demo,
    [switch]$FontDpiOnly,
    [switch]$CompletionOnly
)

# 本番AUF2を読み込む検査EXEをビルドする。IDE・AviUtl2は起動しない。
$ErrorActionPreference = 'Stop'
$projectDirectory = Split-Path -Parent $PSScriptRoot
$buildDirectory = Join-Path $projectDirectory 'Win64\Verification'
$dcuDirectory = Join-Path $buildDirectory 'DCU'
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $projectDirectory 'Win64\LatestVerification\Images' }
New-Item -ItemType Directory -Path $dcuDirectory -Force | Out-Null
$compiler = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe'
$libraryDirectory = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\lib\Win64\release'
$testProgram = 'Typewriter_Tests'
if ($FontDpiOnly) { $testProgram = 'Typewriter_FontDpiTests' }
Push-Location $PSScriptRoot
try {
    & $compiler '--no-config' '-B' '-Q' '-TX.exe' '-$R+' '-$Q+' '-NSSystem;Winapi;Vcl' `
        "-U$libraryDirectory;$libraryDirectory\JA" "-E$buildDirectory" "-NU$dcuDirectory" "$testProgram.dpr"
    if ($LASTEXITCODE -ne 0) { throw 'Test build failed.' }
    $testArguments = @($PluginPath, $OutputDirectory)
    if ($CompletionOnly -and -not $FontDpiOnly) { $testArguments += '--completion-only' }
    if ($Demo -and -not $FontDpiOnly) { $testArguments += '--demo' }
    & (Join-Path $buildDirectory "$testProgram.exe") @testArguments
    if ($LASTEXITCODE -ne 0) { throw 'Production AUF2 tests failed.' }
}
finally { Pop-Location }
