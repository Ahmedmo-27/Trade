param(
  [string]$DeviceId,
  [switch]$CheckOnly
)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
  $output = Join-Path (Get-Location) 'build\verification'
  New-Item -ItemType Directory -Force -Path $output | Out-Null
  $log = Join-Path $output 'checks.txt'
  Set-Content -Encoding UTF8 -Path $log -Value "Trade checks $(Get-Date -Format s)"
  function Invoke-TradeCheck([string]$Program, [string[]]$Options) {
    $name = "$Program $($Options[0])"
    Add-Content -Encoding UTF8 -Path $log -Value $name
    # Windows PowerShell stops on any stderr text, so judge by the exit code below.
    $ErrorActionPreference = 'Continue'
    # Use one encoding for both native output and PowerShell messages.
    & $Program @Options 2>&1 | ForEach-Object {
      $line = $_.ToString()
      Add-Content -LiteralPath $log -Value $line -Encoding UTF8
      Write-Output $line
    }
    if ($LASTEXITCODE -ne 0) { throw "$name failed. See $log" }
  }
  Invoke-TradeCheck node @('server/handler.test.mjs')
  Invoke-TradeCheck node @('server/app.test.mjs')
  Invoke-TradeCheck node @('server/push.test.mjs')
  Invoke-TradeCheck flutter @('pub', 'get')
  Invoke-TradeCheck flutter @('analyze', '--no-pub', '--no-fatal-infos')
  # Parallel test files hung when the PC ran low on disk space and memory.
  Invoke-TradeCheck flutter @('test', '--no-pub', '--concurrency=1', '--reporter', 'expanded')
  Invoke-TradeCheck npm @('ci', '--prefix', 'tool/db', '--ignore-scripts', '--no-fund', '--no-audit')
  Invoke-TradeCheck node @('--test', 'tool/db/trades.test.mjs')
  if ($CheckOnly) { return }

  $config = 'client.json'
  if (-not (Test-Path -LiteralPath $config)) {
    throw 'Copy client.example.json to client.json and enter the Node server address.'
  }
  $settings = Get-Content $config -Raw | ConvertFrom-Json
  if ($settings.SERVER_URL -notmatch '^https://|^http://10\.0\.2\.2:\d+$') {
    throw 'Set SERVER_URL to an HTTPS address, or http://10.0.2.2:3000 for the Android emulator.'
  }
  Invoke-TradeCheck flutter @('build', 'apk', '--debug', '--no-pub', "--dart-define-from-file=$config")
  $apk = 'build\app\outputs\flutter-apk\app-debug.apk'
  Get-FileHash $apk | Out-String | Add-Content -Encoding UTF8 -Path $log
  if ($DeviceId) {
    Invoke-TradeCheck flutter @('install','--debug','-d',$DeviceId,"--use-application-binary=$apk")
  }
  Write-Output "APK: $apk"
  Write-Output "Results: $log"
} finally {
  Pop-Location
}
