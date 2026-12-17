param([string]$DeviceId)

$ErrorActionPreference = 'Stop'
$taskApiUrl = 'http://127.0.0.1:8000'
$taskAdbCommand = Get-Command adb -ErrorAction SilentlyContinue
$taskAdbPath = if ($taskAdbCommand) { $taskAdbCommand.Source } else { $null }
if (-not $taskAdbPath) {
    $taskSdkRoots = @($env:ANDROID_SDK_ROOT, $env:ANDROID_HOME, (Join-Path $env:LOCALAPPDATA 'Android\Sdk'))
    foreach ($taskSdkRoot in $taskSdkRoots) {
        if (-not $taskSdkRoot) { continue }
        $taskCandidate = Join-Path $taskSdkRoot 'platform-tools\adb.exe'
        if (Test-Path -LiteralPath $taskCandidate -PathType Leaf) {
            $taskAdbPath = $taskCandidate
            break
        }
    }
}
if (-not $taskAdbPath) { throw 'Android platform-tools was not found. Install it with Android Studio SDK Manager.' }

try {
    $taskHealth = Invoke-RestMethod -Uri "$taskApiUrl/health" -TimeoutSec 5
    if ($taskHealth.status -ne 'ok' -or $taskHealth.database -ne 'postgresql') { throw 'Unexpected health response.' }
} catch {
    throw 'HRM backend is unavailable at port 8000. From the HRM project root, run .\backend\start-local.ps1 first.'
}

$taskDevicesOutput = & $taskAdbPath devices
if ($LASTEXITCODE -ne 0) { throw 'Could not read Android devices.' }
$taskDeviceIds = @($taskDevicesOutput | ForEach-Object {
    if ($_ -match '^(\S+)\s+device(?:\s|$)') { $Matches[1] }
})
if ($DeviceId) {
    if ($DeviceId -notin $taskDeviceIds) { throw 'Selected device is not available. Connect USB, unlock the phone and allow USB debugging.' }
} elseif ($taskDeviceIds.Count -eq 1) {
    $DeviceId = $taskDeviceIds[0]
} elseif ($taskDeviceIds.Count -eq 0) {
    throw 'No authorized Android device. Connect USB, unlock the phone and allow USB debugging.'
} else {
    throw 'Several devices are connected. Run this script with -DeviceId followed by the ID from adb devices.'
}

& $taskAdbPath -s $DeviceId reverse tcp:8000 tcp:8000 | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Could not forward the Android API port over USB.' }
$taskMappings = & $taskAdbPath -s $DeviceId reverse --list
if ($LASTEXITCODE -ne 0 -or -not ($taskMappings -match '^\S+\s+tcp:8000\s+tcp:8000\s*$')) {
    throw 'The USB API forwarding rule could not be verified.'
}
Write-Host "HRM USB API connection ready for device $DeviceId at $taskApiUrl."
Write-Host 'Return to HRM and retry the failed screen. No APK reinstall or sign-out is needed.'
Write-Host 'Keep USB connected; rerun this script after reconnecting the phone.'
