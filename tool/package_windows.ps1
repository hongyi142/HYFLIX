# Run after flutter build windows --release with Inno Setup 7.
param([string]$Compiler = 'build/inno7/ISCC.exe')
$ErrorActionPreference = 'Stop'
Push-Location "$PSScriptRoot/.."
try {
    $version = ((Get-Item build/windows/x64/runner/Release/hyflix.exe).VersionInfo.ProductVersion -split '\+')[0]
    $out = (New-Item -Force -ItemType Directory "build/release-v$version").FullName
    & $Compiler /Q "/O$out" "/DMyVersion=$version" windows\installer\payload.iss
    if ($LASTEXITCODE) { throw 'Inno Setup failed' }
    $net = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
    $options = @(
        '/nologo','/target:winexe','/platform:x64','/optimize',
        "/out:$out\HYFLIX-Setup.exe", '/win32icon:windows\runner\resources\app_icon.ico',
        "/r:$net\WPF\PresentationCore.dll", "/r:$net\WPF\PresentationFramework.dll",
        "/r:$net\WPF\WindowsBase.dll", '/r:System.Xaml.dll','/r:System.Windows.Forms.dll',
        "/resource:$out\payload.exe,payload", '/resource:windows\installer\Setup.xaml,layout',
        '/resource:windows\installer\background.png,Backdrop',
        '/resource:macos\Runner\Assets.xcassets\AppIcon.appiconset\app_icon_256.png,Logo'
    )
    & "$net/csc.exe" @options windows\installer\Setup.cs
    if ($LASTEXITCODE) { throw 'Setup build failed' }
} finally {
    Pop-Location
}
