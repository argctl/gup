param(
    [double]$ThresholdPercent = 1.0,   # how much GPU to count as "using"
    [int]$IntervalSeconds = 5          # check interval
)

# Processes you expect to use GPU without a UI (whitelist)
$IgnoreNames = @(
    'dwm',       # Desktop Window Manager
    'System',
    'csrss',
    'fontdrvhost'
)

function Get-GpuUsageSnapshot {
    $counters = Get-Counter '\GPU Engine(*)\Utilization Percentage'

    $counters.CounterSamples |
        Where-Object { $_.Path -match 'pid_(\d+)' } |
        Group-Object {
            [regex]::Match($_.Path, 'pid_(\d+)').Groups[1].Value
        } |
        ForEach-Object {
            $procId = [int]$_.Name
            $proc = Get-Process -Id $procId -ErrorAction SilentlyContinue
            if (-not $proc) { return }

            $total = ($_.Group.CookedValue | Measure-Object -Sum).Sum

            [PSCustomObject]@{
                PID      = $procId
                Process  = $proc.ProcessName
                GPU_Util = [math]::Round([double]$total, 2)
            }
        }
}

Write-Host "Monitoring for windowless GPU activity... (Ctrl+C to stop)"

while ($true) {
    $snapshot = Get-GpuUsageSnapshot

    $offenders =
        $snapshot |
        Where-Object {
            $_.GPU_Util -ge $ThresholdPercent -and
            -not ($IgnoreNames -contains $_.Process)
        } |
        ForEach-Object {
            $p = Get-Process -Id $_.PID -ErrorAction SilentlyContinue
            if (-not $p) { return }

            $hasWindow = $p.MainWindowHandle -ne 0

            if (-not $hasWindow) {
                [PSCustomObject]@{
                    Time     = Get-Date
                    PID      = $_.PID
                    Process  = $_.Process
                    GPU_Util = $_.GPU_Util
                }
            }
        }

    if ($offenders) {
        foreach ($o in $offenders) {
            # BASIC NOTIFICATION: write to console
            Write-Warning ("[{0}] GPU {1:N2}% - {2} (PID {3}) with NO window" -f `
                $o.Time, $o.GPU_Util, $o.Process, $o.PID)

            # Example: write to event log instead (uncomment after creating the source)
            # Write-EventLog -LogName Application -Source 'GpuHeadlessMonitor' `
            #     -EventId 1001 -EntryType Warning `
            #     -Message ("GPU {0:N2}% - {1} (PID {2}) with no window." -f `
            #                $o.GPU_Util, $o.Process, $o.PID)
        }
    }

    Start-Sleep -Seconds $IntervalSeconds
}

