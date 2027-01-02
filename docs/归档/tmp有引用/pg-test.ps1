$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-pgtest.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$msg=Join-Path $root 'tools\mpv-msg.ps1'
function Msg([string]$pipe,[string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 250 | Out-Null }
function RunClip([string]$key,[string]$clip,[double]$dur,[object[]]$spans) {
  $pipe='sm-pg-'+$key
  $log=Join-Path $root ('_tmp\pg-'+$key+'.log')
  Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
  $arg='--force-window=yes --geometry=1600x900 --pause --save-position-on-quit=no --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = (Join-Path $pkg 'mpv.exe'); $psi.Arguments = $arg; $psi.WorkingDirectory = $pkg; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $p = [System.Diagnostics.Process]::Start($psi); Start-Sleep -Seconds 3
  Msg $pipe 'script-message tl-set 0 1'
  Start-Sleep -Milliseconds 200
  foreach ($sp in $spans) {
    $a = $dur/2 - $sp/2; $b = $dur/2 + $sp/2
    Msg $pipe ('script-message tl-set ' + $a.ToString('F4',[System.Globalization.CultureInfo]::InvariantCulture) + ' ' + $b.ToString('F4',[System.Globalization.CultureInfo]::InvariantCulture))
    Start-Sleep -Milliseconds 350
    Msg $pipe 'script-message tl-hit-ov -0.5'
    Start-Sleep -Milliseconds 600
  }
  Msg $pipe 'quit'; Start-Sleep -Seconds 2
}
RunClip '30s' (Join-Path $root 'reference\标尺素材-30s-30fps.mp4') 30 @(6.4967,1.4133,5.0000)
RunClip '30min' (Join-Path $root 'reference\标尺素材-30min-30fps.mp4') 1800 @(626.5000,219.2700,76.3333,26.5333,9.2000,3.1333)
RunClip '1h' (Join-Path $root 'reference\ref-CFR-23976-60min.mp4') 3606.4167 @(1283.9200,459.5000,163.8750,58.2900,20.8300,7.4600)
Copy-Item $bk $ui -Force
Write-Output 'pg test done'