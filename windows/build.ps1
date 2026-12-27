param([switch]$Check,[switch]$Repack,[string]$Site = (Split-Path -Parent $PSScriptRoot),[string]$Python = 'python')
$ErrorActionPreference = 'Stop'
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
if (-not (Test-Path -LiteralPath $framework)) { $framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319' }
$compiler = Join-Path $framework 'csc.exe'
$build = Join-Path $PSScriptRoot 'build'
$pack = Join-Path $build 'assets.zip'
if ($Repack -or -not (Test-Path -LiteralPath $pack)) {
    & $Python (Join-Path $PSScriptRoot 'pack_assets.py') $Site
    if ($LASTEXITCODE -ne 0) { throw 'Asset build failed' }
}
$arguments = @('/nologo','/optimize+','/checked-','/langversion:5','/codepage:65001','/platform:anycpu','/warn:4',"/resource:$pack,assets.zip","/win32icon:$build\app.ico","/win32manifest:$PSScriptRoot\app.manifest")
foreach ($name in @('System','System.Core','System.Drawing','System.Xml','System.Xaml','System.Windows.Forms','System.IO.Compression','System.IO.Compression.FileSystem','System.Web','System.Web.Extensions')) {
    $arguments += "/reference:$framework\$name.dll"
}
foreach ($name in @('WindowsBase','PresentationCore','PresentationFramework')) { $arguments += "/reference:$framework\WPF\$name.dll" }
foreach ($xaml in (Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.xaml' -File)) { $arguments += ('/resource:' + $xaml.FullName + ',' + $xaml.Name) }
if ($Check) { $arguments += @('/target:exe','/main:AnimatedPointer.Checks','/define:CHECK',"/out:$build\Check.exe") }
else { $arguments += @('/target:winexe','/main:AnimatedPointer.Program',"/out:$build\AnimatedPointer.exe") }
$arguments += @((Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' -File).FullName)
& $compiler @arguments
if ($LASTEXITCODE -ne 0) { throw 'C# build failed' }
Write-Output 'C# build succeeded'
