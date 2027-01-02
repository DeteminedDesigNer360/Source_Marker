param([string]$Scenes)
$root = 'C:\Users\Frisk\Documents\Source_Marker_United'
$mpvdir = Join-Path $root 'source-marker-united-1.2.0-alpha-r58\mpv-player'
$pc = Join-Path $mpvdir 'portable_config'
$lua = Join-Path $root 'tools\probes\tl-cgroup.lua'
$a60 = Join-Path $root 'reference\ref-CFR-23976-60min.mp4'
$a30s = Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$a30m = Join-Path $root 'reference\标尺素材-30min-30fps.mp4'
$s60 = '1','2','3','4','5','6','7','8','3b','4b','9','17','18','19','20','21','24','25','26'
$s30s = '10','11','12','13','14','48','49'
$bk = Join-Path $root '_tmp\ui-A-retest-2026-12-27.json'
foreach ($sc in $Scenes.Split(',')) {
  Copy-Item $bk (Join-Path $pc 'source-markers-ui.json') -Force
  $a = $a30m
  if ($s60 -contains $sc) { $a = $a60 } elseif ($s30s -contains $sc) { $a = $a30s }
  $arg = '--terminal=no --vo=null --ao=null --script-opts="source-markers-tl_dbg=file,tl-cgroup-scene=' + $sc + '" --script="' + $lua + '" "' + $a + '"'
  $p = Start-Process -FilePath (Join-Path $mpvdir 'mpv.com') -ArgumentList $arg -WorkingDirectory $mpvdir -Wait -NoNewWindow -PassThru
  Write-Output ('scene ' + $sc + ' exit=' + $p.ExitCode)
}