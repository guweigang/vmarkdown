param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$OutputDirectory
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WindowCapture {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr window, int x, int y, int w, int h, bool paint);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
}
'@

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("vmarkdown-visual-" + [guid]::NewGuid())
New-Item -ItemType Directory $scratch | Out-Null
try {
Expand-Archive -LiteralPath $Archive -DestinationPath "$scratch/extracted"
$exe = (Resolve-Path $scratch/extracted/VMarkdown-Desktop-windows-x64/VMarkdown-Desktop.exe).Path
$workspace = (New-Item -ItemType Directory "$scratch/samples").FullName
New-Item -ItemType Directory "$workspace/Notes" | Out-Null
'# Release notes' | Set-Content "$workspace/Notes/Release.md"
'# Keyboard shortcuts' | Set-Content "$workspace/Shortcuts.md"
$fixture = Join-Path $workspace 'Workspace Guide.md'
@'
# Workspace Guide · 项目指南

Edit, read, and review Markdown in the same workspace.

## First steps

> Keep the file tree and outline visible while you work.

- [x] Open the workspace
- [ ] Review the document
- To jump to a heading, click its **outline entry**.

## Useful examples

| Mode | Shortcut |
| --- | --- |
| Edit | Ctrl+1 |
| Read | Ctrl+2 |

Try `vmarkdown preview README.md` in the terminal.
'@ | Set-Content $fixture -Encoding utf8NoBOM
New-Item -ItemType Directory -Force $OutputDirectory | Out-Null
$out = (Resolve-Path -LiteralPath $OutputDirectory).Path
foreach ($theme in @('light', 'dark')) {
  $profile = (New-Item -ItemType Directory "$scratch/profile-$theme").FullName
  New-Item -ItemType Directory "$profile/vmd" | Out-Null
  @{appearance=$theme; language='en'} | ConvertTo-Json | Set-Content "$profile/vmd/preferences.json" -Encoding utf8NoBOM
  $proc = Start-Process $exe -ArgumentList ('"' + $fixture + '"') -Environment @{APPDATA=$profile} -PassThru
  try {
    $until = [DateTime]::UtcNow.AddSeconds(20)
    do {
      Start-Sleep -Milliseconds 250
      $proc.Refresh()
      if ($proc.HasExited) { throw "The app exited: $($proc.ExitCode)" }
    } until ($proc.MainWindowTitle.StartsWith('Workspace Guide.md') -or [DateTime]::UtcNow -ge $until)
    if (!$proc.MainWindowTitle.StartsWith('Workspace Guide.md')) { throw 'Sample document did not open.' }
    $hwnd = $proc.MainWindowHandle
    $desktop = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $width = [Math]::Min(1280, $desktop.Width - 16)
    $height = [Math]::Min(850, $desktop.Height - 16)
    if (![WindowCapture]::MoveWindow($hwnd, $desktop.X + 8, $desktop.Y + 8, $width, $height, $true)) { throw 'Could not position the app window.' }
    [void][WindowCapture]::SetForegroundWindow($hwnd)
    Start-Sleep -Seconds 2
    $rect = New-Object WindowCapture+Rect
    if (![WindowCapture]::GetWindowRect($hwnd, [ref]$rect)) { throw 'Could not determine the app bounds.' }
    $bitmap = [Drawing.Bitmap]::new($rect.Right - $rect.Left, $rect.Bottom - $rect.Top)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    try {
      $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bitmap.Size)
      $bitmap.Save("$out/windows-$theme.png", [Drawing.Imaging.ImageFormat]::Png)
    } finally { $graphics.Dispose(); $bitmap.Dispose() }
    Write-Host "Captured $theme at $([WindowCapture]::GetDpiForWindow($hwnd)) DPI."
  } finally {
    if (!$proc.HasExited -and (!$proc.CloseMainWindow() -or !$proc.WaitForExit(5000))) {
      Stop-Process -InputObject $proc -Force
      $proc.WaitForExit()
    }
    $proc.Dispose()
  }
}
} finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force
}
