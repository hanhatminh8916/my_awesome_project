[CmdletBinding()]
param()

$services = @(
    'agent1\inventoryService',
    'agent1\orderService',
    'agent1\productService',
    'agent1\revenueService',
    'agent2\inventoryService',
    'agent2\orderService',
    'agent2\productService',
    'agent2\revenueService',
    'manager\automationActionService',
    'manager\centralAPIGateway',
    'manager\centralAnalyticsService',
    'manager\dataAggregationService',
    'manager\masterDataService',
    'manager\reportService',
    'manager\alertService'
)

$results = New-Object System.Collections.Generic.List[object]

foreach ($svc in $services) {
    $path = Join-Path 'J:\mana2' $svc
    Write-Host "=== Building $svc ===" -ForegroundColor Cyan
    Push-Location $path
    try {
        $output = & .\mvnw.cmd package -DskipTests -q 2>&1
        $exit = $LASTEXITCODE
        if ($exit -eq 0) {
            Write-Host "  OK: $svc" -ForegroundColor Green
            $results.Add([pscustomobject]@{ Service = $svc; Status = 'OK'; ExitCode = $exit })
        } else {
            Write-Host "  FAIL: $svc (exit $exit)" -ForegroundColor Red
            $lastLines = $output | Select-Object -Last 30
            $lastLines | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkRed }
            $results.Add([pscustomobject]@{ Service = $svc; Status = 'FAIL'; ExitCode = $exit })
        }
    } catch {
        Write-Host "  ERROR: $svc - $_" -ForegroundColor Red
        $results.Add([pscustomobject]@{ Service = $svc; Status = 'ERROR'; ExitCode = -1 })
    } finally {
        Pop-Location
    }
}

Write-Host "`n=== SUMMARY ===" -ForegroundColor Yellow
$results | Format-Table -AutoSize

$failures = $results | Where-Object { $_.Status -ne 'OK' }
if ($failures.Count -gt 0) {
    Write-Host "`nFAILED/TOTAL: $($failures.Count)/$($results.Count)" -ForegroundColor Red
    exit 1
} else {
    Write-Host "`nALL OK: $($results.Count)/$($results.Count)" -ForegroundColor Green
    exit 0
}
