$ErrorActionPreference = 'Stop'
$taskApiUrl = 'http://127.0.0.1:8000'
$taskPortListeners = @(Get-NetTCPConnection -LocalPort 8000 -State Listen -ErrorAction SilentlyContinue)
if ($taskPortListeners.Count -gt 0) {
    $taskHrmRunning = $false
    try {
        $taskHealth = Invoke-RestMethod -Uri "$taskApiUrl/health" -TimeoutSec 3
        $taskApiSchema = Invoke-RestMethod -Uri "$taskApiUrl/openapi.json" -TimeoutSec 3
        $taskHrmRunning = $taskHealth.status -eq 'ok' -and
            $taskApiSchema.info.title -eq 'HRM Employee Administration' -and
            $null -ne $taskApiSchema.paths.'/api/admin/employees'
    } catch {
        $taskHrmRunning = $false
    }
    if ($taskHrmRunning) {
        if ($taskHealth.database -ne 'postgresql') {
            throw 'An older HRM backend is running. Stop it before starting the PostgreSQL version.'
        }
        Write-Host "HRM backend is already running at $taskApiUrl. You can use the app now."
        return
    }
    $taskListenerIds = ($taskPortListeners.OwningProcess | Select-Object -Unique) -join ', '
    throw "Port 8000 is in use by process $taskListenerIds, but the HRM API is not responding. Stop that process before starting the backend."
}

Set-Location -LiteralPath $PSScriptRoot
$env:HRM_USE_FIREBASE_CLI = 'true'
$env:FIREBASE_PROJECT_ID = 'hrm-datn-640d8'
& "$PSScriptRoot/.venv/Scripts/python.exe" "$PSScriptRoot/tools/prepare_database.py"
if ($LASTEXITCODE -ne 0) {
    throw 'PostgreSQL setup failed. Check DATABASE_URL in backend/.env.'
}
& "$PSScriptRoot/.venv/Scripts/python.exe" -m uvicorn app.main:app --host 127.0.0.1 --port 8000
