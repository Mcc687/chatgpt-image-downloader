# Keep this file ASCII so Windows PowerShell 5.1 can read it without a BOM.
$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$TempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\')
$FixtureRoot = Join-Path $TempRoot ("gpt-downloader-install-test-" + [Guid]::NewGuid().ToString("N"))
$OriginalLocalAppData = $env:LOCALAPPDATA
$ExtensionId = "abcdefghijklmnopabcdefghijklmnop"
$ExpectedRegistryPath = "HKCU:\Software\Google\Chrome\NativeMessagingHosts\com.gpt_image_downloader.host"
$Registration = @{}

# Capture only the installer's expected registry writes.
function New-Item {
  param([string]$Path, [switch]$Force)
  if ($Path -ne $ExpectedRegistryPath) { throw "Unexpected registry creation: $Path" }
  $Registration.CreatedPath = $Path
}

function Set-Item {
  param([string]$Path, [string]$Value)
  if ($Path -ne $ExpectedRegistryPath) { throw "Unexpected registry write: $Path" }
  $Registration.Path = $Path
  $Registration.Value = $Value
}

try {
  # A non-ASCII path detects silent mojibake as well as JSON parse failures.
  $ChineseFolder = [string][char]0x4E2D + [char]0x6587
  $ExtensionRoot = Join-Path $FixtureRoot $ChineseFolder
  $NativeRoot = Join-Path $ExtensionRoot "native-host"
  $LocalAppData = Join-Path $FixtureRoot "LocalAppData"
  $ProfileRoot = Join-Path $LocalAppData "Google\Chrome\User Data\Default"
  [System.IO.Directory]::CreateDirectory($NativeRoot) | Out-Null
  [System.IO.Directory]::CreateDirectory($ProfileRoot) | Out-Null
  Copy-Item -LiteralPath (Join-Path $ProjectRoot "native-host\install-native-helper.ps1") -Destination $NativeRoot
  Copy-Item -LiteralPath (Join-Path $ProjectRoot "native-host\gpt-image-downloader-host.exe") -Destination $NativeRoot

  $Settings = @{}
  $Settings[$ExtensionId] = @{ path = $ExtensionRoot }
  $Preferences = @{ extensions = @{ settings = $Settings } } | ConvertTo-Json -Depth 6
  $Utf8 = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText((Join-Path $ProfileRoot "Secure Preferences"), $Preferences, $Utf8)
  $env:LOCALAPPDATA = $LocalAppData

  & (Join-Path $NativeRoot "install-native-helper.ps1")

  $ManifestPath = Join-Path $NativeRoot "native-host-manifest.json"
  if ($Registration.CreatedPath -ne $ExpectedRegistryPath -or $Registration.Path -ne $ExpectedRegistryPath -or $Registration.Value -ne $ManifestPath) {
    throw "Installer did not register the generated manifest at the expected path."
  }
  $Manifest = [System.IO.File]::ReadAllText($ManifestPath, $Utf8) | ConvertFrom-Json
  if ($Manifest.name -ne "com.gpt_image_downloader.host" -or $Manifest.type -ne "stdio") {
    throw "Installer generated invalid native host metadata."
  }
  if ($Manifest.path -ne (Join-Path $NativeRoot "gpt-image-downloader-host.exe")) {
    throw "Installer generated an incorrect executable path."
  }
  if (@($Manifest.allowed_origins).Count -ne 1 -or $Manifest.allowed_origins[0] -ne "chrome-extension://$ExtensionId/") {
    throw "Installer authorized an incorrect extension ID."
  }
  Write-Host "Installer regression check passed (UTF-8 preferences and Chinese path)." -ForegroundColor Green
} finally {
  $env:LOCALAPPDATA = $OriginalLocalAppData
  $ResolvedFixtureRoot = [System.IO.Path]::GetFullPath($FixtureRoot)
  if ((Split-Path -Parent $ResolvedFixtureRoot) -ne $TempRoot -or (Split-Path -Leaf $ResolvedFixtureRoot) -notmatch '^gpt-downloader-install-test-[a-f0-9]{32}$') {
    throw "Unexpected test cleanup path: $ResolvedFixtureRoot"
  }
  if (Test-Path -LiteralPath $ResolvedFixtureRoot) {
    Remove-Item -LiteralPath $ResolvedFixtureRoot -Recurse -Force
  }
}
