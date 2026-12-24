$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot
$root = 'D:\Trade-Build'
$target = Join-Path $root ('Trade-' + (Get-Date -Format yyyyMMdd-HHmmss))
$env:FLUTTER_ROOT = 'D:\Development\flutter'
$env:ANDROID_HOME = 'D:\AndroidSDK'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_AVD_HOME = 'D:\Android\Avd'
$env:ANDROID_USER_HOME = 'D:\Android\UserHome'
$env:JAVA_HOME = 'D:\Android\jbr'
$env:GRADLE_USER_HOME = 'D:\GradleCache'
$env:npm_config_cache = Join-Path $root 'npm-cache'
$env:PUB_CACHE = Join-Path $root 'pub-cache'
$env:Path = "$env:FLUTTER_ROOT\bin;$env:ANDROID_HOME\platform-tools;$env:JAVA_HOME\bin;$env:Path"
$adb = "$env:ANDROID_HOME\platform-tools\adb.exe"
$emulator = "$env:ANDROID_HOME\emulator\emulator.exe"
foreach ($file in @($adb,$emulator,"$source\client.json","$env:FLUTTER_ROOT\bin\flutter.bat")) {
  if (!(Test-Path -LiteralPath $file)) { throw "Missing $file" }
}
New-Item -ItemType Directory -Path $target | Out-Null
Write-Host "Building a separate copy in $target"
robocopy.exe $source $target /E /XJ /R:1 /W:1 /NFL /NDL /XD .git .gradle .dart_tool .kotlin .cxx build node_modules .idea .temp /XF local.properties .flutter-plugins* .env .env.local
if ($LASTEXITCODE -ge 8) { throw 'Project copy failed' }
Set-Location -LiteralPath $target
if (Get-Command code -ErrorAction SilentlyContinue) { & code --new-window $target }
& .\tool\verify.ps1
$apk = Join-Path $target 'build\app\outputs\flutter-apk\app-debug.apk'
if (!(Test-Path -LiteralPath $apk)) { throw 'No debug APK was produced' }
function Get-TradePixel {
  foreach ($line in (& $adb devices)) {
    if ($line -match '^(emulator-\d+)\s+device$') {
      $serial = $Matches[1]
      if ((& $adb -s $serial emu avd name) -contains 'Pixel_7') { return $serial }
    }
  }
}
& $adb start-server
$device = Get-TradePixel
if (!$device) {
  Start-Process -FilePath $emulator -ArgumentList '-avd','Pixel_7','-no-snapshot-load','-no-snapshot-save'
}
$deadline = (Get-Date).AddMinutes(5)
do {
  Start-Sleep -Seconds 3
  $device = Get-TradePixel
  if ($device -and ((& $adb -s $device shell getprop sys.boot_completed) -eq '1')) { break }
  if ((Get-Date) -gt $deadline) { throw "Pixel_7 did not boot. APK saved at $apk" }
} while ($true)
& $adb -s $device install -r $apk
if ($LASTEXITCODE) { throw 'APK installation failed' }
& $adb -s $device shell am start -W -n com.example.trade/.MainActivity
if ($LASTEXITCODE) { throw 'App launch failed' }
Start-Sleep -Seconds 3
if (!(& $adb -s $device shell pidof com.example.trade)) { throw 'Trade exited after launch' }
Write-Host "APK saved at $apk"
