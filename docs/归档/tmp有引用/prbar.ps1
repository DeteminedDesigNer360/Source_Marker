param([string]$Action, [int]$X = 976, [int]$Y = 1010, [int]$GapMs = 100, [int]$HoldMs = 35, [int]$Count = 1, [int]$DX2 = 0, [string]$Out = '')
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public class BarT {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
}
"@
[void][BarT]::SetProcessDPIAware()
if ($Action -eq 'zoom') {
  for ($i=0; $i -lt $Count; $i++) {
    [BarT]::keybd_event(0xBB, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 45
    [BarT]::keybd_event(0xBB, 0, 2, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 90
  }
  Write-Output ('zoom ' + $Count)
} elseif ($Action -eq 'shot') {
  $bmp = New-Object System.Drawing.Bitmap 1210, 170
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen(570, 860, 0, 0, (New-Object System.Drawing.Size 1210, 170))
  $bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
  Write-Output ('shot ' + $Out)
} elseif ($Action -eq 'dbl') {
  [void][BarT]::SetCursorPos($X, $Y)
  Start-Sleep -Milliseconds 180
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  function SpinTo([long]$t) { while ($sw.ElapsedMilliseconds -lt $t) { Start-Sleep -Milliseconds 1 } }
  [BarT]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
  SpinTo $HoldMs
  [BarT]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
  $up1 = $sw.ElapsedMilliseconds
  SpinTo ($up1 + $GapMs)
  if ($DX2 -ne 0) { [void][BarT]::SetCursorPos($X + $DX2, $Y) }
  [BarT]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
  $d2 = $sw.ElapsedMilliseconds
  SpinTo ($d2 + $HoldMs)
  [BarT]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
  Write-Output ('dbl gap=' + $GapMs + ' actual_up1_down2=' + ($d2 - $up1) + ' down1_down2=' + $d2)
}
