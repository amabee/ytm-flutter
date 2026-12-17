[CmdletBinding()]
param(
    [ValidateRange(1, 3600)]
    [int]$Samples = 30,

    [ValidateRange(1, 60)]
    [int]$IntervalSeconds = 2,

    [string]$Serial,

    [string]$Adb = 'adb'
)

$ErrorActionPreference = 'Stop'
$package = 'dev.ytmflutter.ytm_flutter'
$budgetBytes = 150000000

if ($Adb -eq 'adb' -and !(Get-Command adb -ErrorAction SilentlyContinue)) {
    $sdkAdb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    if (Test-Path -LiteralPath $sdkAdb) {
        $Adb = $sdkAdb
    }
}

$deviceArgs = @()
if ($Serial) {
    $deviceArgs = @('-s', $Serial)
}

$state = & $Adb @deviceArgs get-state
if ($LASTEXITCODE -ne 0 -or $state -ne 'device') {
    throw 'ADB needs one authorized Android device. Use -Serial if multiple devices are connected.'
}

$peakBytes = 0L
Write-Host 'Sampling YTM Flutter. Keep audio playing during this run.'

for ($sample = 1; $sample -le $Samples; $sample++) {
    $memory = & $Adb @deviceArgs shell dumpsys meminfo $package
    if ($LASTEXITCODE -ne 0) {
        throw "ADB failed during sample $sample."
    }

    $pss = [regex]::Match(($memory -join "`n"), '(?m)^\s*TOTAL PSS:\s+(\d+)')
    if (!$pss.Success) {
        throw "YTM Flutter's total PSS was unavailable during sample $sample. Check that the app is running."
    }

    $bytes = [long]$pss.Groups[1].Value * 1024
    $peakBytes = [Math]::Max($peakBytes, $bytes)
    Write-Output ('Sample {0}/{1}  {2:N2} MB PSS' -f $sample, $Samples, ($bytes / 1000000))

    if ($sample -lt $Samples) {
        Start-Sleep -Seconds $IntervalSeconds
    }
}

Write-Output ('Peak  {0:N2} MB PSS ({1} bytes)' -f ($peakBytes / 1000000), $peakBytes)
if ($peakBytes -ge $budgetBytes) {
    throw 'Playback reached or exceeded the 150 MB PSS budget.'
}
Write-Output 'Playback stayed under 150 MB PSS in all samples.'
