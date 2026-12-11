$ErrorActionPreference = 'Stop'
$installer = Join-Path ([IO.Path]::GetTempPath()) ("GitDigest-vs-BuildTools-{0}.exe" -f [guid]::NewGuid())

try {
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1')
    Write-Host 'Downloading Microsoft Visual Studio 2022 Build Tools...'
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://aka.ms/vs/17/release/vs_BuildTools.exe' -OutFile $installer
    $signature = Get-AuthenticodeSignature -LiteralPath $installer
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)CN=Microsoft Corporation(?:,|$)') {
        throw 'The downloaded installer does not have a valid Microsoft signature.'
    }

    Write-Host 'Installing the MSVC x64/x86 tools and Windows 11 SDK. Approve the Windows administrator prompt if shown.'
    $setup = Start-Process -FilePath $installer -Verb RunAs -Wait -PassThru -ArgumentList @(
        '--passive', '--wait', '--norestart',
        '--add', 'Microsoft.VisualStudio.Workload.VCTools',
        '--add', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
        '--add', 'Microsoft.VisualStudio.Component.Windows11SDK.26100'
    )
    if ($setup.ExitCode -in 1641, 3010) {
        throw 'Setup requires a restart. Restart Windows and run Build-EXE.bat again.'
    }
    if ($setup.ExitCode -ne 0) {
        throw "Visual Studio Build Tools setup exited with code $($setup.ExitCode)."
    }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} finally {
    [IO.File]::Delete($installer)
}
