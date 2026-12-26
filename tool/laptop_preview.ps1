# Opens Tabi on a virtual Android phone on this laptop.
#
#   Double-click "Run Tabi on laptop.bat" in the project folder, or:
#   powershell -ExecutionPolicy Bypass -File tool\laptop_preview.ps1
#
# It starts the phone, builds the app from the code as it is now, installs it
# and keeps the app connected: after a change in the code, press r in this
# window to see it at once (R restarts the app, q quits).
#
# -ApkOnly installs the last built APK instead of building (quicker to open,
# but without r).
param([switch]$ApkOnly)

$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$phone = 'tabi_preview'
$app = 'com.example.real_world_exploration'
$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
$adb = "$sdk\platform-tools\adb.exe"
$emulator = "$sdk\emulator\emulator.exe"

function Stop-WithMessage($text) {
  Write-Host "`n$text" -ForegroundColor Yellow
  exit 1
}

function Get-VirtualPhone {
  & $adb devices | Select-String '^(emulator-\d+)\s+device' |
    ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -First 1
}

if (-not (Test-Path $emulator)) {
  Stop-WithMessage "The Android emulator isn't installed at $sdk. Install it from Android Studio: Settings > Android SDK > SDK Tools > Android Emulator."
}

if (-not (Get-VirtualPhone)) {
  if ((& $emulator -list-avds) -notcontains $phone) {
    Stop-WithMessage "The virtual phone '$phone' doesn't exist. Make one with that name in Android Studio: Device Manager > Create device."
  }
  Write-Host 'Starting the phone (about a minute)...'
  # Fixed name servers: the phone otherwise keeps the ones from the Wi-Fi it
  # was started on, and loses the internet when the laptop changes network.
  Start-Process $emulator -ArgumentList '-avd', $phone, '-memory', '4096', '-no-snapshot', '-no-boot-anim', '-gpu', 'auto', '-dns-server', '8.8.8.8,1.1.1.1'
}

$until = (Get-Date).AddMinutes(4)
do {
  Start-Sleep -Seconds 2
  $id = Get-VirtualPhone
  $ready = $id -and ((& $adb -s $id shell getprop sys.boot_completed) -join '').Trim() -eq '1'
} until ($ready -or (Get-Date) -gt $until)
if (-not $ready) { Stop-WithMessage "The phone didn't start in 4 minutes. Close its window and try again." }
Write-Host "The phone is ready ($id)."

Set-Location $project
if ($ApkOnly) {
  $apk = 'build\app\outputs\flutter-apk\app-debug.apk'
  if (-not (Test-Path $apk)) { Stop-WithMessage 'No APK yet. Run this without -ApkOnly first.' }
  & $adb -s $id install -r $apk
  if ($LASTEXITCODE -ne 0) { Stop-WithMessage "The app couldn't be installed (see above)." }
  & $adb -s $id shell monkey -p $app -c android.intent.category.LAUNCHER 1 | Out-Null
  Write-Host 'Tabi is open on the phone.'
} else {
  Write-Host 'Building and opening Tabi (2 to 5 minutes the first time)...'
  flutter run -d $id
}
