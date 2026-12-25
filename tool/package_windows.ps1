# Packs build\windows\x64\runner\Release into build\installer\hello-setup.exe
# and writes the matching build\installer\version.json.
$ErrorActionPreference = 'Stop'

function Stop-WithMessage([string]$Message) {
    Write-Host "ERROR: $Message" -ForegroundColor Red
    exit 1
}

try {
    $root = Split-Path -Parent $PSScriptRoot
    $outDir = Join-Path $root 'build\installer'
    $setup = Join-Path $outDir 'hello-setup.exe'
    $json = Join-Path $outDir 'version.json'

    # Remove old output first, so a failed run never leaves files to upload.
    foreach ($old in $setup, $json) {
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
    }

    $pubspec = [IO.File]::ReadAllText((Join-Path $root 'pubspec.yaml'))
    if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$') {
        Stop-WithMessage 'pubspec.yaml has no version like 1.2.3+4.'
    }
    $version = $Matches[1]
    $build = [int]$Matches[2]

    $exe = Join-Path $root 'build\windows\x64\runner\Release\hello.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        Stop-WithMessage "hello.exe not found. Build the Windows release first. ($exe)"
    }
    $exeVersion = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
    if ("$exeVersion".Trim() -ne "$version+$build") {
        Stop-WithMessage "hello.exe is version '$exeVersion' but pubspec.yaml is '$version+$build'. Build the Windows release again."
    }

    $iscc = @(
        ${env:ProgramFiles(x86)}
        $env:ProgramFiles
        $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Programs' })
    ) | Where-Object { $_ } |
        ForEach-Object { Join-Path $_ 'Inno Setup 6\ISCC.exe' } |
        Where-Object { Test-Path -LiteralPath $_ } |
        Select-Object -First 1
    if (-not $iscc) {
        Stop-WithMessage 'ISCC.exe not found. Install Inno Setup 6 from https://jrsoftware.org/isdl.php'
    }

    & $iscc /Qp "/DMyAppVersion=$version" (Join-Path $root 'installer.iss')
    if ($LASTEXITCODE -ne 0) { Stop-WithMessage "Inno Setup failed (exit code $LASTEXITCODE)." }
    if (-not (Test-Path -LiteralPath $setup)) { Stop-WithMessage "Inno Setup did not create $setup" }

    $sha = (Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant()
    $text = [ordered]@{ build = $build; version = $version; sha256 = $sha } | ConvertTo-Json
    [IO.File]::WriteAllText($json, $text, [Text.Encoding]::ASCII)
}
catch {
    Stop-WithMessage $_.Exception.Message
}

Write-Host "Done: version $version, build $build" -ForegroundColor Green
Write-Host "  $setup"
Write-Host "  $json"
