param(
    [string]$Pkg = 'C:\Users\Frisk\Documents\Source_Marker_United\source-marker-united-1.2.0-alpha-r46',
    [string]$Media = 'C:\Users\Frisk\Documents\Source_Marker_United\reference\标尺素材-30s-30fps.mp4'
)
$ErrorActionPreference = 'Stop'
$cs = @"
using System;
using System.Runtime.InteropServices;
public class DragKeys {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(ref POINT p);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT p);
  public static int[] ClientOrigin(IntPtr hWnd) { POINT p; p.X=0; p.Y=0; ClientToScreen(hWnd, ref p); return new int[]{p.X, p.Y}; }
  public static void Chord(byte mod, byte vk) { keybd_event(mod,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(60); keybd_event(vk,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(90); keybd_event(vk,0,2,UIntPtr.Zero); System.Threading.Thread.Sleep(40); keybd_event(mod,0,2,UIntPtr.Zero); }
}
"@
Add-Type -TypeDefinition $cs

$tmp = Join-Path $Pkg '..\_tmp'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$log = Join-Path $tmp 'leave.log'
if (Test-Path $log) { Remove-Item $log -Force }
Get-Process mpv -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$exe = Join-Path $Pkg 'mpv-player\mpv.exe'
$argLine = '--force-window=yes --geometry=1280x720+40+60 --keep-open=yes --pause=yes --msg-level=all=v --log-file="' + $log + '" "' + $Media + '"'
Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c start "" "' + $exe + '" ' + $argLine) -NoNewWindow
Start-Sleep -Seconds 9
$proc = Get-Process mpv -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { throw 'mpv 没起来' }
$h = $proc.MainWindowHandle
[DragKeys]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 800
$org = [DragKeys]::ClientOrigin($h)
Write-Output ("客户区原点(屏幕逻辑坐标): " + $org[0] + "," + $org[1])

function Move-To([int]$ox, [int]$oy) {
    [DragKeys]::SetCursorPos($org[0] + $ox, $org[1] + $oy) | Out-Null
}
function Glide-To([int]$tox, [int]$toy) {
    $sx = [DragKeys]::SetCursorPos; $p = New-Object DragKeys+POINT
    [DragKeys]::GetCursorPos([ref]$p) | Out-Null
    $steps = [Math]::Max(1, [Math]::Ceiling([Math]::Max([Math]::Abs($tox-$p.X), [Math]::Abs($toy-$p.Y)) / 12))
    for ($i = 1; $i -le $steps; $i++) {
        $x = [int]($p.X + ($tox-$p.X) * $i / $steps); $y = [int]($p.Y + ($toy-$p.Y) * $i / $steps)
        [DragKeys]::SetCursorPos($x, $y) | Out-Null
        Start-Sleep -Milliseconds 18
    }
}

Start-Sleep -Milliseconds 1500
Get-Process mpv -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400
Get-Content $log -Encoding UTF8 | Select-String '面板几何' | Select-Object -First 2 | ForEach-Object { $_.Line }