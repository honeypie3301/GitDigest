$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
$cache = Join-Path $PWD 'build\desktop-tools'

function Invoke-Step($program, $arguments) {
    & $program @arguments
    if ($LASTEXITCODE -ne 0) { throw "$program exited with code $LASTEXITCODE." }
}

function Install-Download($url, $sha256, $fileName, $install) {
    $staging = New-Item -ItemType Directory -Path (Join-Path $cache ("download-{0}" -f [guid]::NewGuid()))
    $download = Join-Path $staging.FullName $fileName
    try {
        Invoke-Step curl.exe @('--fail', '--location', '--retry', '2', '--connect-timeout', '30', '--speed-limit', '1024', '--speed-time', '60', '--silent', '--show-error', '--output', $download, $url)
        if ($sha256 -notmatch '^[a-f0-9]{64}$' -or (Get-FileHash -LiteralPath $download).Hash -ne $sha256) {
            throw "Checksum verification failed for $url."
        }
        & $install $download
    } finally {
        [IO.File]::Delete($download)
        [IO.Directory]::Delete($staging.FullName)
    }
}

function Get-PublishedChecksum($url) {
    $content = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 30).Content
    if ($content -is [byte[]]) { $content = [Text.Encoding]::ASCII.GetString($content) }
    return ($content.Trim() -split '\s+')[0]
}

function Test-Node {
    if (!(Get-Command node.exe -ErrorAction SilentlyContinue) -or !(Get-Command npm.cmd -ErrorAction SilentlyContinue)) { return $false }
    & node.exe -e "process.exit(process.arch === 'x64' && parseInt(process.versions.node, 10) >= 22 ? 0 : 1)"
    return $LASTEXITCODE -eq 0
}

function Test-Jdk($bin) {
    if (!$bin) { return $false }
    foreach ($tool in 'java.exe', 'javac.exe', 'jar.exe', 'jlink.exe', '..\jmods\java.base.jmod', '..\jmods\java.logging.jmod') {
        if (!(Test-Path -LiteralPath (Join-Path $bin $tool) -PathType Leaf)) { return $false }
    }
    return $true
}

function Test-Rust {
    if (!(Get-Command cargo.exe -ErrorAction SilentlyContinue) -or !(Get-Command rustc.exe -ErrorAction SilentlyContinue)) { return $false }
    $ErrorActionPreference = 'Continue'
    $version = & rustc.exe -vV 2>$null
    return $LASTEXITCODE -eq 0 -and $version -contains 'host: x86_64-pc-windows-msvc'
}

try {
    # Windows PowerShell can otherwise inherit modules built for PowerShell 7.
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Utility\Microsoft.PowerShell.Utility.psd1')
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    if (!(Test-Node)) {
        $node = Join-Path $cache 'node-x64'
        $env:Path = "$node;$env:Path"
        if (!(Test-Node)) {
            Write-Host 'Downloading Node.js 24 LTS...'
            $base = 'https://nodejs.org/download/release/latest-v24.x'
            $checksums = (Invoke-WebRequest -Uri "$base/SHASUMS256.txt" -UseBasicParsing).Content
            if ($checksums -notmatch '(?m)^([a-f0-9]{64})[ \t]+(node-(v[\d.]+)-win-x64\.zip)\r?$') { throw 'Node.js x64 ZIP is missing from the release checksums.' }
            $hash = $Matches[1]
            $file = $Matches[2]
            $version = $Matches[3]
            Install-Download "https://nodejs.org/download/release/$version/$file" $hash 'node.zip' {
                param($archive)
                New-Item -ItemType Directory -Force -Path $node | Out-Null
                Invoke-Step tar.exe @('-xf', $archive, '-C', $node, '--strip-components', '1')
            }
        }
        if (!(Test-Node)) { throw 'Node.js and npm could not be initialized.' }
    }

    $javac = Get-Command javac.exe -ErrorAction SilentlyContinue
    $javaBin = if ($javac) { Split-Path -Parent $javac.Source }
    if (!(Test-Jdk $javaBin)) {
        $jdk = Join-Path $cache 'jdk-21-x64'
        $javaBin = Join-Path $jdk 'bin'
        if (!(Test-Jdk $javaBin)) {
            Write-Host 'Downloading Microsoft OpenJDK 21...'
            $url = 'https://aka.ms/download-jdk/microsoft-jdk-21-windows-x64.zip'
            $hash = Get-PublishedChecksum "$url.sha256sum.txt"
            Install-Download $url $hash 'jdk.zip' {
                param($archive)
                New-Item -ItemType Directory -Force -Path $jdk | Out-Null
                Invoke-Step tar.exe @('-xf', $archive, '-C', $jdk, '--strip-components', '1')
            }
        }
        if (!(Test-Jdk $javaBin)) { throw 'JDK 21 could not be initialized.' }
    }
    $env:Path = "$javaBin;$env:Path"

    $cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
    $env:Path = "$(Join-Path $cargoHome 'bin');$env:Path"
    if (!(Test-Rust)) {
        $env:CARGO_HOME = Join-Path $cache 'cargo'
        $env:RUSTUP_HOME = Join-Path $cache 'rustup'
        $env:RUSTUP_TOOLCHAIN = 'stable-x86_64-pc-windows-msvc'
        $env:Path = "$(Join-Path $env:CARGO_HOME 'bin');$env:Path"
        if (!(Test-Rust)) {
            Write-Host 'Downloading Rust for Windows x64 MSVC...'
            $url = 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe'
            $hash = Get-PublishedChecksum "$url.sha256"
            Install-Download $url $hash 'rustup-init.exe' {
                param($installer)
                Invoke-Step $installer @('-y', '--no-modify-path', '--profile', 'minimal', '--default-host', 'x86_64-pc-windows-msvc', '--default-toolchain', 'stable')
            }
        }
        if (!(Test-Rust)) { throw 'Rust x64 MSVC could not be initialized.' }
    }

    Invoke-Step npm.cmd @('ci', '--prefer-offline', '--no-audit', '--no-fund')
    Write-Host 'Building GitDigest portable app and installer...'
    Invoke-Step npm.cmd @('run', 'build:desktop')
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
