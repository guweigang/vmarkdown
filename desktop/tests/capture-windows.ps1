param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$FastDragOnly,
    [string]$ScrollFixture,
    [switch]$FallbackOnly,
    [switch]$CanvasOnly
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WindowCapture {
    private delegate bool ChildCallback(IntPtr window, IntPtr data);
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)]
    private struct Point { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)]
    private struct ScrollInfo { public uint Size, Mask; public int Min, Max; public uint Page; public int Pos, Track; }
    [StructLayout(LayoutKind.Sequential)]
    private struct ScrollBarInfo {
        public uint Size;
        public Rect Bounds;
        public int Button, ThumbTop, ThumbBottom, Reserved;
        public uint State0, State1, State2, State3, State4, State5;
    }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr window, int x, int y, int w, int h, bool paint);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr root, ChildCallback callback, IntPtr data);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool GetScrollInfo(IntPtr window, int bar, ref ScrollInfo info);
    [DllImport("user32.dll")] private static extern bool GetScrollBarInfo(IntPtr window, int bar, ref ScrollBarInfo info);
    [DllImport("user32.dll")] private static extern bool GetClientRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] private static extern bool ClientToScreen(IntPtr window, ref Point point);
    [DllImport("user32.dll")] private static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] private static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
    [DllImport("user32.dll")] private static extern bool RedrawWindow(IntPtr window, IntPtr rect, IntPtr region, uint flags);
    [DllImport("user32.dll")] private static extern IntPtr SendMessageW(IntPtr window, uint message, UIntPtr wparam, IntPtr lparam);
    [DllImport("user32.dll")] private static extern IntPtr GetMenu(IntPtr window);
    [DllImport("user32.dll")] private static extern IntPtr GetSubMenu(IntPtr menu, int index);
    [DllImport("user32.dll")] private static extern int GetMenuItemCount(IntPtr menu);
    [DllImport("user32.dll")] private static extern uint GetMenuItemID(IntPtr menu, int index);
    [DllImport("user32.dll")] private static extern bool GetMenuItemRect(IntPtr window, IntPtr menu, uint index, out Rect rect);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetMenuString(
        IntPtr menu, uint item, System.Text.StringBuilder text, int capacity, uint flags);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetWindowStyle(IntPtr window, int index);

    private static int MenuPosition(IntPtr menu, string title) {
        for (var i = 0; i < GetMenuItemCount(menu); i++) {
            var buffer = new System.Text.StringBuilder(128);
            GetMenuString(menu, (uint)i, buffer, buffer.Capacity, 0x400);
            if (buffer.ToString().Split('\t')[0].Replace("&", "") == title) return i;
        }
        return -1;
    }
    public static void OpenAbout(IntPtr window) {
        var menu = GetMenu(window);
        var help = GetSubMenu(menu, MenuPosition(menu, "Help"));
        var index = MenuPosition(help, "About VMarkdown");
        if (index < 0) throw new InvalidOperationException("About VMarkdown menu item not found.");
        SendMessageW(window, 0x111, (UIntPtr)GetMenuItemID(help, index), IntPtr.Zero);
    }
    public static Rect FirstMenuBounds(IntPtr window) {
        if (!GetMenuItemRect(window, GetMenu(window), 0, out var bounds))
            throw new InvalidOperationException("Native menu bar item not found.");
        return bounds;
    }
    public static Rect ImageBounds(IntPtr root) {
        var bounds = new Rect();
        EnumChildWindows(root, (window, data) => {
            var name = new System.Text.StringBuilder(24);
            GetClassName(window, name, name.Capacity);
            if (!name.ToString().Equals("STATIC", StringComparison.OrdinalIgnoreCase)) return true;
            // SS_BITMAP identifies the image control independently of its pixels.
            if (!IsWindowVisible(window) || (GetWindowStyle(window, -16) & 0x1f) != 0x0e) return true;
            GetWindowRect(window, out bounds);
            return false;
        }, IntPtr.Zero);
        if (bounds.Right <= bounds.Left || bounds.Bottom <= bounds.Top)
            throw new InvalidOperationException("Image control not found.");
        return bounds;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(
        IntPtr window, System.Text.StringBuilder name, int capacity);

    [DllImport("dwmapi.dll")] public static extern int DwmFlush();

    private static ScrollInfo VerticalScroll(IntPtr window) {
        var info = new ScrollInfo { Size = (uint)Marshal.SizeOf<ScrollInfo>(), Mask = 0x17 };
        GetScrollInfo(window, 1, ref info);
        return info;
    }
    public static IntPtr DocumentScroll(IntPtr root) {
        IntPtr result = IntPtr.Zero;
        int largest = 0;
        EnumChildWindows(root, (window, data) => {
            if (!IsWindowVisible(window) || !GetClientRect(window, out var rect)) return true;
            var info = VerticalScroll(window);
            int area = rect.Right * rect.Bottom;
            if (rect.Right >= 360 && rect.Bottom >= 250 && info.Page > 0 && info.Max > info.Page * 3 && area > largest) {
                result = window;
                largest = area;
            }
            return true;
        }, IntPtr.Zero);
        return result;
    }
    public static string WindowClass(IntPtr window) {
        var name = new System.Text.StringBuilder(128);
        GetClassName(window, name, name.Capacity);
        return name.ToString();
    }
    public static int ScrollPosition(IntPtr window) { return VerticalScroll(window).Pos; }
    public static int TallestPaintSurface(IntPtr viewport) {
        int maximum = 0;
        for (var window = GetWindow(viewport, 5); window != IntPtr.Zero; window = GetWindow(window, 2)) {
            if (IsWindowVisible(window) && GetWindowRect(window, out var rect) && rect.Right > rect.Left)
                maximum = Math.Max(maximum, rect.Bottom - rect.Top);
        }
        return maximum;
    }
    [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr window, uint relation);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr GetProp(IntPtr window, string name);
    public static int PresentedOffset(IntPtr window) {
        return (int)GetProp(window, "UI2DocumentPresentedOffset").ToInt64() - 1;
    }
    public static long PresentedScene(IntPtr window) {
        return GetProp(window, "UI2DocumentPresentedScene").ToInt64();
    }
    public static IntPtr DocumentCanvas(IntPtr root) {
        IntPtr result = IntPtr.Zero;
        EnumChildWindows(root, (window, data) => {
            if (!IsWindowVisible(window) || PresentedOffset(window) < 0) return true;
            result = window;
            return false;
        }, IntPtr.Zero);
        return result;
    }
    public static int VisibleDescendants(IntPtr root, string kind) {
        var count = 0;
        EnumChildWindows(root, (window, data) => {
            if (IsWindowVisible(window) && WindowClass(window).Equals(kind, StringComparison.OrdinalIgnoreCase)) count++;
            return true;
        }, IntPtr.Zero);
        return count;
    }
    private static uint ViewCommand(IntPtr window, string title) {
        var menu = GetMenu(window);
        var view = GetSubMenu(menu, MenuPosition(menu, "View"));
        var index = MenuPosition(view, title);
        return index < 0 ? uint.MaxValue : GetMenuItemID(view, index);
    }
    public static bool HasView(IntPtr window, string title) {
        return ViewCommand(window, title) != uint.MaxValue;
    }
    public static void SwitchView(IntPtr window, string title) {
        var command = ViewCommand(window, title);
        if (command == uint.MaxValue) throw new InvalidOperationException("View menu item not found: " + title);
        SendMessageW(window, 0x111, (UIntPtr)command, IntPtr.Zero);
    }
    public static int ScrollTrackPosition(IntPtr window) { return VerticalScroll(window).Track; }
    public static IntPtr PointerWindow(int x, int y) { return WindowFromPoint(new Point {X = x, Y = y}); }
    [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(Point point);
    public static void ScrollToTop(IntPtr window) { SendMessageW(window, 0x115, (UIntPtr)6, IntPtr.Zero); }
    public static Rect ScrollBarBounds(IntPtr window) {
        var info = new ScrollBarInfo { Size = (uint)Marshal.SizeOf<ScrollBarInfo>() };
        if (!GetScrollBarInfo(window, -5, ref info))
            throw new InvalidOperationException("Native vertical scrollbar not found.");
        return info.Bounds;
    }
    public static Rect Thumb(IntPtr window) {
        var info = new ScrollBarInfo { Size = (uint)Marshal.SizeOf<ScrollBarInfo>() };
        if (!GetScrollBarInfo(window, -5, ref info) || info.ThumbBottom <= info.ThumbTop)
            throw new InvalidOperationException("Native vertical scrollbar thumb not found.");
        return new Rect { Left = info.Bounds.Left, Right = info.Bounds.Right,
            Top = info.Bounds.Top + info.ThumbTop, Bottom = info.Bounds.Top + info.ThumbBottom };
    }
    public static void MovePointer(int x, int y) {
        if (!SetCursorPos(x, y)) throw new InvalidOperationException("Could not position the pointer.");
    }
    public static void SetPointerDown(bool down) { mouse_event(down ? 2u : 4u, 0, 0, 0, UIntPtr.Zero); }
    public static Rect Viewport(IntPtr window) {
        var origin = new Point();
        if (!GetClientRect(window, out var rect) || !ClientToScreen(window, ref origin))
            throw new InvalidOperationException("Could not capture the document viewport.");
        return new Rect { Left = origin.X + 4, Top = origin.Y,
            Right = origin.X + rect.Right - 4, Bottom = origin.Y + rect.Bottom - 4 };
    }
    public static void RepaintViewport(IntPtr window) {
        // Invalidate, erase and finish all child paints at the current scroll position.
        if (!RedrawWindow(window, IntPtr.Zero, IntPtr.Zero, 0x185))
            throw new InvalidOperationException("Could not refresh the reference viewport.");
    }
}
'@

function Assert-TextPixels($bitmap, $theme, $rect, $minimum, $label) {
  # Count high-contrast ink in the saved capture rather than just checking that
  # the controls exist. The Win32 hit-test overlay used to cover the body.
  $count = 0
  for ($y = $rect.Top; $y -lt $rect.Bottom; $y++) {
    for ($x = $rect.Left; $x -lt $rect.Right; $x++) {
      $p = $bitmap.GetPixel($x, $y)
      $brightness = (3 * $p.R + 6 * $p.G + $p.B) / 10
      if (($theme -eq 'light' -and $brightness -lt 130) -or
          ($theme -eq 'dark' -and $brightness -gt 135)) {
        $count++
        if ($count -ge $minimum) { return }
      }
    }
  }
  throw "No visible $label in the $theme capture."
}

function Get-ViewportBitmap([IntPtr]$scroll) {
  $rect = [WindowCapture]::Viewport($scroll)
  $bitmap = [Drawing.Bitmap]::new($rect.Right - $rect.Left, $rect.Bottom - $rect.Top)
  $graphics = [Drawing.Graphics]::FromImage($bitmap)
  try {
    $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bitmap.Size)
    return $bitmap
  } catch {
    $bitmap.Dispose()
    throw
  } finally { $graphics.Dispose() }
}

function Assert-VisiblePng([IntPtr]$root, [string]$label, [string]$out) {
  $canvas = [WindowCapture]::DocumentCanvas($root)
  if ($label -notlike '*-about-logo' -and $canvas -ne [IntPtr]::Zero) {
    $bitmap = Get-ViewportBitmap $canvas
    try {
      $bitmap.Save("$out/windows-$label.png", [Drawing.Imaging.ImageFormat]::Png)
      for ($y = 2; $y -lt $bitmap.Height - 2; $y++) {
        for ($x = 16; $x -lt $bitmap.Width - 30; $x++) {
          $pixel = $bitmap.GetPixel($x, $y)
          if ($pixel.R -lt 220 -or $pixel.G -gt 100 -or $pixel.B -gt 90) { continue }
          # The fixture is an orange rectangle, with a transparent margin.
          $middle = $bitmap.GetPixel($x + 18, $y + 1)
          $margin = $bitmap.GetPixel($x - 2, $y)
          $background = $bitmap.GetPixel($x - 9, $y)
          if ($middle.ToArgb() -eq $pixel.ToArgb() -and $margin.ToArgb() -eq $background.ToArgb() -and
              $margin.ToArgb() -ne $pixel.ToArgb()) { return }
        }
      }
      throw "The canvas did not paint the orange PNG with a transparent margin in $label."
    } finally { $bitmap.Dispose() }
  }
  $rect = [WindowCapture]::ImageBounds($root)
  $bitmap = [Drawing.Bitmap]::new($rect.Right - $rect.Left + 2, $rect.Bottom - $rect.Top)
  $graphics = [Drawing.Graphics]::FromImage($bitmap)
  try {
    $graphics.CopyFromScreen($rect.Left - 2, $rect.Top, 0, 0, $bitmap.Size)
    $bitmap.Save("$out/windows-$label.png", [Drawing.Imaging.ImageFormat]::Png)
    $colored = 0
    for ($y = 0; $y -lt $bitmap.Height; $y++) {
      for ($x = 2; $x -lt $bitmap.Width; $x++) {
        $pixel = $bitmap.GetPixel($x, $y)
        if ([Math]::Max($pixel.R, [Math]::Max($pixel.G, $pixel.B)) -
            [Math]::Min($pixel.R, [Math]::Min($pixel.G, $pixel.B)) -ge 30) { $colored++ }
      }
    }
    if ($colored -lt 100) { throw "No visible PNG colors in $label." }
    if ($bitmap.GetPixel(4, 2).ToArgb() -ne $bitmap.GetPixel(0, 2).ToArgb()) {
      throw "The transparent PNG corner did not show the page background in $label."
    }
    Write-Host "PASS: $label displays a PNG with transparent corners."
  } finally { $graphics.Dispose(); $bitmap.Dispose() }
}

function Get-BitmapDigest($bitmap) {
  $data = [IO.MemoryStream]::new()
  try {
    $bitmap.Save($data, [Drawing.Imaging.ImageFormat]::Png)
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($data.ToArray()))
  } finally { $data.Dispose() }
}

function Test-DocumentThumbDrag([IntPtr]$root, [string]$theme, [string]$mode, [string]$out) {
  $scroll = [WindowCapture]::DocumentScroll($root)
  if ($scroll -eq [IntPtr]::Zero) { throw 'The long document has no native scrollbar.' }
  [WindowCapture]::ScrollToTop($scroll)
  Start-Sleep -Milliseconds 400
  if ($theme -eq 'dark') {
    $bar = [WindowCapture]::ScrollBarBounds($scroll)
    $sample = [Drawing.Bitmap]::new(1, 1)
    $brush = [Drawing.Graphics]::FromImage($sample)
    try {
      $brush.CopyFromScreen([int](($bar.Left + $bar.Right) / 2),
        [int](($bar.Top + 3 * $bar.Bottom) / 4), 0, 0, $sample.Size)
      $track = $sample.GetPixel(0, 0)
      if ($track.R -gt 75 -or $track.G -gt 75 -or $track.B -gt 75) {
        throw "The native scrollbar track is still light in dark $mode."
      }
    } finally { $brush.Dispose(); $sample.Dispose() }
  }
  $thumb = [WindowCapture]::Thumb($scroll)
  $x = [int](($thumb.Left + $thumb.Right) / 2)
  $y = [int](($thumb.Top + $thumb.Bottom) / 2)
  $previous = [WindowCapture]::ScrollPosition($scroll)
  [WindowCapture]::MovePointer($x, $y)
  [WindowCapture]::SetPointerDown($true)
  $samples = [Collections.Generic.List[double]]::new()
  try {
    $captureAt = @(16, 40, 66)
    $steps = $captureAt + @(1..22 | ForEach-Object { $_ * 3 })
    foreach ($delta in ($steps | Sort-Object -Unique)) {
      $timer = [Diagnostics.Stopwatch]::StartNew()
      [WindowCapture]::MovePointer($x, $y + $delta)
      $until = [DateTime]::UtcNow.AddSeconds(5)
      do {
        $position = [WindowCapture]::ScrollPosition($scroll)
        if ($position -le $previous) { [Threading.Thread]::Sleep(4) }
      } until ($position -gt $previous -or [DateTime]::UtcNow -ge $until)
      if ($position -le $previous) { throw 'Dragging the native thumb did not move the document.' }
      $previous = $position
      $samples.Add($timer.Elapsed.TotalMilliseconds)
      if ($delta -notin $captureAt) { continue }
      Start-Sleep -Milliseconds 180
      $dragging = Get-ViewportBitmap $scroll
      try {
        $dragging.Save("$out/windows-$theme-$mode-thumb-$delta.png", [Drawing.Imaging.ImageFormat]::Png)
        Assert-TextPixels $dragging $theme ([Drawing.Rectangle]::new(0, 0, $dragging.Width, $dragging.Height)) 300 'document text during thumb tracking'
        [WindowCapture]::RepaintViewport($scroll)
        $reference = Get-ViewportBitmap $scroll
        try {
          if ((Get-BitmapDigest $dragging) -ne (Get-BitmapDigest $reference)) {
            $reference.Save("$out/windows-$theme-$mode-thumb-$delta-repaint.png", [Drawing.Imaging.ImageFormat]::Png)
            throw "Thumb tracking differed from a full repaint at scroll position $position ($theme)."
          }
        } finally { $reference.Dispose() }
      } finally { $dragging.Dispose() }
    }
  } finally { [WindowCapture]::SetPointerDown($false) }
  $sorted = @($samples | Sort-Object)
  $p95 = $sorted[[int][Math]::Ceiling($sorted.Count * 0.95) - 1]
  Write-Host ("PASS: {0}/{1} native thumb drag repaints before release. Input to scrollbar position P95 {2:F1} ms ({3} samples)." -f $theme, $mode, $p95, $samples.Count)
}

function Compare-CanvasCheckpoint([IntPtr]$scroll, [string]$label, [string]$out) {
  $deadline = [DateTime]::UtcNow.AddSeconds(3)
  do {
    [void][WindowCapture]::DwmFlush()
    $pos = [WindowCapture]::ScrollPosition($scroll)
    $scene = [WindowCapture]::PresentedScene($scroll)
    if ($scene -le 0 -or [WindowCapture]::PresentedOffset($scroll) -ne $pos) {
      Start-Sleep -Milliseconds 20
      continue
    }
    $first = Get-ViewportBitmap $scroll
    try {
      if ([WindowCapture]::PresentedScene($scroll) -ne $scene -or
          [WindowCapture]::PresentedOffset($scroll) -ne $pos) { continue }
      [WindowCapture]::RepaintViewport($scroll)
      [void][WindowCapture]::DwmFlush()
      if ([WindowCapture]::PresentedScene($scroll) -ne $scene -or
          [WindowCapture]::ScrollPosition($scroll) -ne $pos -or
          [WindowCapture]::PresentedOffset($scroll) -ne $pos) { continue }
      $second = Get-ViewportBitmap $scroll
      try {
        if ([WindowCapture]::PresentedScene($scroll) -ne $scene -or
            [WindowCapture]::PresentedOffset($scroll) -ne $pos) { continue }
        if ((Get-BitmapDigest $first) -ne (Get-BitmapDigest $second)) {
          $first.Save("$out/$label-$pos-dragging.png")
          $second.Save("$out/$label-$pos-repainted.png")
          throw "$label changed pixels when the same painted scene and offset were repainted at $pos."
        }
        $theme = $label.Split('-')[0]
        Assert-TextPixels $first $theme ([Drawing.Rectangle]::new(0, 0, $first.Width, $first.Height)) 260 'rendered document text'
        if ($pos -gt 32768) { $first.Save("$out/$label-$pos.png") }
        return $pos
      } finally { $second.Dispose() }
    } finally { $first.Dispose() }
  } while ([DateTime]::UtcNow -lt $deadline)
  throw "$label never presented a stable scene at the current thumb position."
}

function Test-RapidThumbDrag([IntPtr]$root, [string]$label, [string]$expectedClass, [string]$out) {
  $scroll = [WindowCapture]::DocumentScroll($root)
  $class = [WindowCapture]::WindowClass($scroll)
  if ($scroll -eq [IntPtr]::Zero -or ($expectedClass -and $class -ne $expectedClass) -or
      (!$expectedClass -and $class -eq 'RichEdit50W')) {
    throw "Unexpected $label document viewport: $class"
  }
  Write-Host "${label}: $class"
  if ($CanvasOnly) {
    if ([WindowCapture]::PresentedOffset($scroll) -lt 0) { throw "$label did not present a document canvas." }
    if ([WindowCapture]::VisibleDescendants($scroll, 'Static') -ne 0) { throw "$label still mounts native text or image windows." }
  }
  [WindowCapture]::ScrollToTop($scroll)
  Start-Sleep -Milliseconds 200
  $thumb = [WindowCapture]::Thumb($scroll)
  $bar = [WindowCapture]::ScrollBarBounds($scroll)
  $x = [int](($thumb.Left + $thumb.Right) / 2)
  $y = [int](($thumb.Top + $thumb.Bottom) / 2)
  $travel = $bar.Bottom - ($thumb.Bottom - $thumb.Top) - $y - 25
  $previous = [WindowCapture]::ScrollPosition($scroll)
  $mismatches = 0
  $compared = 0
  $viewport = [WindowCapture]::Viewport($scroll)
  $maxSurface = 4 * ($viewport.Bottom - $viewport.Top)
  $surface = [WindowCapture]::TallestPaintSurface($scroll)
  if (!$expectedClass -and $surface -gt $maxSurface) {
    throw "$label uses a $surface px content HWND for a $($viewport.Bottom - $viewport.Top) px viewport."
  }
  $far = $false
  $samples = [Collections.Generic.List[double]]::new()
  [WindowCapture]::MovePointer($x, $y)
  Start-Sleep -Milliseconds 100
  $pointerClass = [WindowCapture]::WindowClass([WindowCapture]::PointerWindow($x, $y))
  Write-Host "Thumb $x,$y, travel $travel, window under it: $pointerClass"
  [WindowCapture]::SetPointerDown($true)
  Start-Sleep -Milliseconds 140
  try {
    foreach ($checkpoint in 0.62, 0.18, 0.76, 0.25, 0.82, 0.34) {
      foreach ($fraction in 0.90, 0.08, 0.67, 0.12, $checkpoint) {
        [WindowCapture]::MovePointer($x, $y + [int]($travel * $fraction))
        [Threading.Thread]::Sleep(7)
      }
      $timer = [Diagnostics.Stopwatch]::StartNew()
      $deadline = [DateTime]::UtcNow.AddSeconds(3)
      if ($CanvasOnly) {
        do {
          [void][WindowCapture]::DwmFlush()
          $position = [WindowCapture]::ScrollPosition($scroll)
          $presented = [WindowCapture]::PresentedOffset($scroll)
          if ($position -ne $previous -and $presented -eq $position) { break }
          Start-Sleep -Milliseconds 8
        } while ([DateTime]::UtcNow -lt $deadline)
        if ($position -eq $previous -or $presented -ne $position) {
          throw "$label did not paint the new scroll position while the button was down. Position=$position presented=$presented"
        }
        $samples.Add($timer.Elapsed.TotalMilliseconds)
      }
      $position = [WindowCapture]::ScrollPosition($scroll)
      while ($position -eq $previous -and [DateTime]::UtcNow -lt $deadline) {
        [Threading.Thread]::Sleep(5)
        $position = [WindowCapture]::ScrollPosition($scroll)
      }
      if ($position -eq $previous) {
        throw "The $label scrollbar did not track the pointer. POS=$position TRACK=$([WindowCapture]::ScrollTrackPosition($scroll))"
      }
      if (!$CanvasOnly) { $samples.Add($timer.Elapsed.TotalMilliseconds) }
      if ($position -gt 32768) { $far = $true }
      $previous = $position
      # A thumb may cross several viewport batches in one burst. Wait for
      # the last position to settle before comparing the same logical frame.
      $settled = 0
      while ($settled -lt 3 -and [DateTime]::UtcNow -lt $deadline) {
        [Threading.Thread]::Sleep(45)
        $next = [WindowCapture]::ScrollPosition($scroll)
        $settled = if ($next -eq $position -and
          (!$CanvasOnly -or [WindowCapture]::PresentedOffset($scroll) -eq $next)) { $settled + 1 } else { 0 }
        $position = $next
      }
      if ($CanvasOnly) {
        $stable = Compare-CanvasCheckpoint $scroll $label $out
        $compared++
        if ($stable -gt 32768) { $far = $true }
        continue
      }
      [void][WindowCapture]::DwmFlush()
      $position = [WindowCapture]::ScrollPosition($scroll)
      $before = Get-ViewportBitmap $scroll
      try {
        [WindowCapture]::RepaintViewport($scroll)
        [void][WindowCapture]::DwmFlush()
        $after = Get-ViewportBitmap $scroll
        try {
          $repaintPosition = [WindowCapture]::ScrollPosition($scroll)
          if ($repaintPosition -ne $position) {
            Write-Host "${label}: position moved during the comparison ($position to $repaintPosition)."
            continue
          }
          $compared++
          if ($position -gt 32768) {
            $before.Save("$out/$label-$position.png")
          }
          if ((Get-BitmapDigest $before) -ne (Get-BitmapDigest $after)) {
            $before.Save("$out/$label-$position-dragging.png")
            $after.Save("$out/$label-$position-repainted.png")
            $mismatches++
          }
        } finally { $after.Dispose() }
      } finally { $before.Dispose() }
    }
  } finally { [WindowCapture]::SetPointerDown($false) }
  if ($mismatches) { throw "$label differed from a full repaint at $mismatches checkpoints." }
  if ($compared -lt 3) { throw "$label never reached enough stable positions for a pixel comparison ($compared)." }
  if (!$expectedClass -and !$far) { throw "$label never crossed the Win32 signed 16-bit coordinate range." }
  $latencies = @($samples | Sort-Object)
  $p95 = $latencies[[int][Math]::Ceiling($latencies.Count * 0.95) - 1]
  $metric = if ($CanvasOnly) { 'presented position' } else { 'thumb position' }
  Write-Host ("PASS: {0} matched a full repaint at {1} checkpoints. {2} P95 {3:F1} ms." -f $label, $compared, $metric, $p95)
}

function Test-RapidDocumentScroll([string]$exe, [string]$workspace, [string]$fallback, [string]$scratch, [string]$out) {
  $rich = Join-Path $workspace 'Long formatted document.md'
  1..120 | ForEach-Object {
    "## Section $_ · 章节"
    ''
    "Row $_ · Ordinary text, **bold text**, *italic text* and " + [char]96 + "code_$_" + [char]96 + " near the top of the viewport."
    ''
  } | Set-Content $rich -Encoding utf8NoBOM
  $failures = [Collections.Generic.List[string]]::new()
  foreach ($theme in @('light', 'dark')) {
    $kinds = if ($FallbackOnly -or $CanvasOnly) { @('fallback') } else { @('richedit', 'fallback') }
    foreach ($kind in $kinds) {
      $fixture = if ($kind -eq 'richedit') { $rich } else { $fallback }
      $profile = (New-Item -ItemType Directory "$scratch/profile-$theme-$kind/vmd" -Force).Parent.FullName
      @{appearance=$theme; language='en'} | ConvertTo-Json | Set-Content "$profile/vmd/preferences.json" -Encoding utf8NoBOM
      $ready = Join-Path $profile 'mode'
      $app = Start-Process $exe -ArgumentList ('"' + $fixture + '"') -Environment @{APPDATA=$profile; VMD_NATIVE_DOCUMENT_READY=$ready} -PassThru
      try {
        $until = [DateTime]::UtcNow.AddSeconds(25)
        do {
          Start-Sleep -Milliseconds 125
          $app.Refresh()
          if ($app.HasExited) { throw "The app exited: $($app.ExitCode)" }
        } until (($app.MainWindowHandle -ne [IntPtr]::Zero -and
          $app.MainWindowTitle.StartsWith([IO.Path]::GetFileName($fixture))) -or [DateTime]::UtcNow -ge $until)
        $root = $app.MainWindowHandle
        if ($root -eq [IntPtr]::Zero) { throw "The $kind document did not open." }
        $screen = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        [void][WindowCapture]::MoveWindow($root, $screen.X + 8, $screen.Y + 8,
          [Math]::Min(1280, $screen.Width - 16), [Math]::Min(850, $screen.Height - 16), $true)
        [void][WindowCapture]::SetForegroundWindow($root)
        Start-Sleep -Milliseconds 800
        $expected = if ($kind -eq 'richedit') { 'RichEdit50W' } else { '' }
        foreach ($mode in @('read', 'edit')) {
          $label = "$theme-$kind-$mode"
          try {
            if ($mode -eq 'edit') {
              [WindowCapture]::SwitchView($root, 'Edit')
              Start-Sleep -Milliseconds 550
            }
            if ($kind -eq 'richedit') {
              $vmdMode = if ($mode -eq 'read') { 'preview' } else { 'edit' }
              if (!(Test-Path $ready) -or (Get-Content $ready -Raw) -notmatch "^${vmdMode}:") {
                throw "The app did not enter native $mode mode."
              }
            }
            Test-RapidThumbDrag $root $label $expected $out
          } catch {
            $failures.Add("${label}: $_")
            Write-Warning $failures[-1]
          }
        }
        if ($CanvasOnly) {
          [WindowCapture]::SwitchView($root, 'Source')
          $until = [DateTime]::UtcNow.AddSeconds(15)
          do {
            Start-Sleep -Milliseconds 150
            $source = [WindowCapture]::VisibleDescendants($root, 'Scintilla')
          } until (($source -eq 1 -and (Test-Path $ready) -and (Get-Content $ready -Raw) -match '^source:') -or [DateTime]::UtcNow -ge $until)
          if ($source -ne 1 -or !(Test-Path $ready) -or (Get-Content $ready -Raw) -notmatch '^source:') {
            $failures.Add("$theme could not return to the native Scintilla source editor.")
          } else {
            Write-Host "PASS: $theme returned from the Markdown viewport to Scintilla."
          }
        }
      } finally {
        if (!$app.HasExited) { Stop-Process -Id $app.Id -Force; [void]$app.WaitForExit(5000) }
        $app.Dispose()
      }
    }
  }
  if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
}

function Test-CanvasEditInput([string]$exe, [string]$scratch) {
  $folder = (New-Item -ItemType Directory "$scratch/canvas-input").FullName
  $profile = (New-Item -ItemType Directory "$folder/profile/vmd" -Force).Parent.FullName
  @{language='en'; appearance='light'} | ConvertTo-Json | Set-Content "$profile/vmd/preferences.json" -Encoding utf8NoBOM
  $fixture = Join-Path $folder 'Canvas Edit Check.md'
  @('# Canvas edit check', '', 'This [link](file://missing.md) keeps the document on the Markdown viewport.') |
    Set-Content $fixture -Encoding utf8NoBOM
  $app = Start-Process $exe -ArgumentList ('"' + $fixture + '"') -Environment @{APPDATA=$profile} -PassThru
  try {
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
      Start-Sleep -Milliseconds 120
      $app.Refresh()
      if ($app.HasExited) { throw 'The canvas edit test app exited.' }
      $root = $app.MainWindowHandle
      $canvas = if ($root -ne [IntPtr]::Zero) { [WindowCapture]::DocumentCanvas($root) } else { [IntPtr]::Zero }
      $canEdit = $canvas -ne [IntPtr]::Zero -and
        $app.MainWindowTitle.StartsWith('Canvas Edit Check.md') -and [WindowCapture]::HasView($root, 'Edit')
    } until ($canEdit -or [DateTime]::UtcNow -ge $deadline)
    if (!$canEdit) { throw 'The edit fixture did not open with a ready document canvas and Edit menu.' }
    [void][WindowCapture]::SetForegroundWindow($root)
    [WindowCapture]::SwitchView($root, 'Edit')
    $deadline = [DateTime]::UtcNow.AddSeconds(5)
    $bounds = $null
    do {
      Start-Sleep -Milliseconds 100
      $canvas = [WindowCapture]::DocumentCanvas($root)
      if ($canvas -ne [IntPtr]::Zero) {
        try { $bounds = [WindowCapture]::Viewport($canvas) } catch {}
      }
    } until ($bounds -or [DateTime]::UtcNow -ge $deadline)
    if (!$bounds) { throw 'No rendered canvas remained after switching to Edit.' }
    [WindowCapture]::MovePointer($bounds.Left + 95, $bounds.Top + 47)
    Start-Sleep -Milliseconds 100
    [WindowCapture]::SetPointerDown($true)
    [WindowCapture]::SetPointerDown($false)
    $deadline = [DateTime]::UtcNow.AddSeconds(4)
    do {
      Start-Sleep -Milliseconds 80
      $editor = [WindowCapture]::VisibleDescendants($canvas, 'Edit')
    } until ($editor -eq 1 -or [DateTime]::UtcNow -ge $deadline)
    if ($editor -ne 1) { throw 'Clicking the rendered heading did not activate the native editing field.' }
    [Windows.Forms.SendKeys]::SendWait('{END}x')
    [Windows.Forms.SendKeys]::SendWait('^s')
    Start-Sleep -Milliseconds 300
    if ([IO.File]::ReadAllText($fixture) -notmatch '(?m)^# Canvas edit checkx\s*$') {
      throw 'The native field did not save a change to the rendered heading.'
    }
    Write-Host 'PASS: Clicking a canvas heading activated one native field, then typing and saving updated the Markdown.'
  } finally {
    if (!$app.HasExited) { Stop-Process -Id $app.Id -Force; [void]$app.WaitForExit(5000) }
    $app.Dispose()
  }
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("vmarkdown-visual-" + [guid]::NewGuid())
New-Item -ItemType Directory $scratch | Out-Null
try {
Expand-Archive -LiteralPath $Archive -DestinationPath "$scratch/extracted"
$exe = (Resolve-Path $scratch/extracted/VMarkdown-Desktop-windows-x64/VMarkdown-Desktop.exe).Path
$workspace = (New-Item -ItemType Directory "$scratch/samples").FullName
New-Item -ItemType Directory "$workspace/Notes" | Out-Null
$image = [Drawing.Bitmap]::new(64, 48)
$painter = [Drawing.Graphics]::FromImage($image)
try {
  $painter.Clear([Drawing.Color]::Transparent)
  $painter.FillRectangle([Drawing.Brushes]::OrangeRed, 8, 8, 48, 32)
  $image.Save("$workspace/图片.png", [Drawing.Imaging.ImageFormat]::Png)
} finally { $painter.Dispose(); $image.Dispose() }
'# Release notes' | Set-Content "$workspace/Notes/Release.md"
'# Keyboard shortcuts' | Set-Content "$workspace/Shortcuts.md"
$fixture = Join-Path $workspace 'Workspace Guide.md'
@'
# Workspace Guide · 项目指南

Edit, read, and review Markdown in the same workspace.

![Image fixture](图片.png)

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
1..65 | ForEach-Object { "`n## Section $_ · Scroll tracking`n`nRendered row $_ uses **bold text**, inline ``code_$_``, and normal text. The surrounding empty rows help reveal stale pixels." } |
    Add-Content $fixture -Encoding utf8NoBOM
New-Item -ItemType Directory -Force $OutputDirectory | Out-Null
$out = (Resolve-Path -LiteralPath $OutputDirectory).Path
if ($FastDragOnly) {
  if ($ScrollFixture) {
    $fixture = (Resolve-Path -LiteralPath $ScrollFixture).Path
  } else {
    1..230 | ForEach-Object {
      ''
      "## Deep section $_"
      ''
      "Rendered row $_ uses **bold**, " + [char]96 + "code_$_" + [char]96 + ", and a line that wraps in the narrow document pane."
      ''
      ([string][char]96 * 3) + 'sh'
      'echo "keep syntax highlighted while dragging"'
      [string][char]96 * 3
    } | Add-Content $fixture -Encoding utf8NoBOM
  }
  Test-RapidDocumentScroll $exe $workspace $fixture $scratch $out
  if ($CanvasOnly) { Test-CanvasEditInput $exe $scratch }
  return
}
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
      if ($theme -eq 'dark') {
        $menu = [WindowCapture]::FirstMenuBounds($hwnd)
        $pixel = $bitmap.GetPixel($menu.Left - $rect.Left + 2, $menu.Top - $rect.Top + 2)
        if ($pixel.R -gt 75 -or $pixel.G -gt 75 -or $pixel.B -gt 75) {
          throw 'The native menu bar item did not follow the dark appearance.'
        }
      }
      # The capture opens the sample with both sidebars. The left pane is
      # 224 logical pixels wide and the mode strip starts 12 pixels after it.
      $dpiScale = [WindowCapture]::GetDpiForWindow($hwnd) / 96
      if ($dpiScale -eq 1 -and $bitmap.Width -ge 780 -and $bitmap.Height -ge 500) {
        Assert-TextPixels $bitmap $theme ([Drawing.Rectangle]::new(280, 130, 380, 105)) 300 'document heading'
        $footer = $bitmap.Height - 44
        Assert-TextPixels $bitmap $theme ([Drawing.Rectangle]::new(251, $footer, 44, 21)) 20 'Edit caption'
        Assert-TextPixels $bitmap $theme ([Drawing.Rectangle]::new(310, $footer, 55, 21)) 20 'Read caption'
        Assert-TextPixels $bitmap $theme ([Drawing.Rectangle]::new(376, $footer, 53, 21)) 20 'Source caption'
      }
    } finally { $graphics.Dispose(); $bitmap.Dispose() }
    Write-Host "Captured $theme at $([WindowCapture]::GetDpiForWindow($hwnd)) DPI."
    Assert-VisiblePng $hwnd "$theme-read-image" $out
    Test-DocumentThumbDrag $hwnd $theme 'read' $out
    [Windows.Forms.SendKeys]::SendWait('^1')
    Start-Sleep -Milliseconds 500
    [WindowCapture]::ScrollToTop([WindowCapture]::DocumentScroll($hwnd))
    Start-Sleep -Milliseconds 400
    Assert-VisiblePng $hwnd "$theme-edit-image" $out
    Test-DocumentThumbDrag $hwnd $theme 'edit' $out
    [WindowCapture]::OpenAbout($hwnd)
    Start-Sleep -Milliseconds 500
    Assert-VisiblePng $hwnd "$theme-about-logo" $out
  } finally {
    if (!$proc.HasExited -and (!$proc.CloseMainWindow() -or !$proc.WaitForExit(5000))) {
      Stop-Process -InputObject $proc -Force
      $proc.WaitForExit()
    }
    $proc.Dispose()
  }
}
$diagram = Join-Path $workspace 'Mermaid Check.md'
@'
# Mermaid Check

```mermaid
flowchart LR
  A[Start] --> B[Finish]
  style A fill:#cc5522
```
'@ | Set-Content -LiteralPath $diagram -Encoding utf8NoBOM
$profile = (New-Item -ItemType Directory "$scratch/profile-mermaid").FullName
$rendererLog = Join-Path $scratch 'mermaid-stderr.txt'
$proc = Start-Process $exe -ArgumentList ('"' + $diagram + '"') -Environment @{APPDATA=$profile} -RedirectStandardError $rendererLog -PassThru
try {
  $until = [DateTime]::UtcNow.AddSeconds(24)
  do {
    Start-Sleep -Milliseconds 250
    $proc.Refresh()
    if ($proc.HasExited) { throw "Mermaid document exited: $($proc.ExitCode)" }
    $hwnd = $proc.MainWindowHandle
    if ($hwnd -eq [IntPtr]::Zero) { continue }
    try {
      $canvas = [WindowCapture]::DocumentCanvas($hwnd)
      if ($canvas -eq [IntPtr]::Zero) {
        $null = [WindowCapture]::ImageBounds($hwnd)
        break
      }
      $diagramFrame = Get-ViewportBitmap $canvas
      try {
        $found = 0
        for ($y = 0; $y -lt $diagramFrame.Height -and $found -lt 25; $y += 4) {
          for ($x = 0; $x -lt $diagramFrame.Width -and $found -lt 25; $x += 4) {
            $pixel = $diagramFrame.GetPixel($x, $y)
            if ($pixel.R -ge 170 -and $pixel.R -lt 230 -and $pixel.G -lt 110 -and $pixel.B -lt 90) { $found++ }
          }
        }
        if ($found -ge 25) { break }
      } finally { $diagramFrame.Dispose() }
    } catch {}
  } while ([DateTime]::UtcNow -lt $until)
  [void][WindowCapture]::SetForegroundWindow($hwnd)
  Start-Sleep -Milliseconds 300
  try {
    $canvas = [WindowCapture]::DocumentCanvas($hwnd)
    $imageRect = if ($canvas -ne [IntPtr]::Zero) { [WindowCapture]::Viewport($canvas) } else { [WindowCapture]::ImageBounds($hwnd) }
  } catch {
    Get-Content $rendererLog
    $windowRect = New-Object WindowCapture+Rect
    if ([WindowCapture]::GetWindowRect($hwnd, [ref]$windowRect)) {
      $screenBitmap = [Drawing.Bitmap]::new($windowRect.Right - $windowRect.Left, $windowRect.Bottom - $windowRect.Top)
      $screenGraphics = [Drawing.Graphics]::FromImage($screenBitmap)
      try {
        $screenGraphics.CopyFromScreen($windowRect.Left, $windowRect.Top, 0, 0, $screenBitmap.Size)
        $screenBitmap.Save("$out/windows-mermaid-window.png", [Drawing.Imaging.ImageFormat]::Png)
      } finally { $screenGraphics.Dispose(); $screenBitmap.Dispose() }
    }
    throw
  }
  $bitmap = [Drawing.Bitmap]::new($imageRect.Right - $imageRect.Left, $imageRect.Bottom - $imageRect.Top)
  $graphics = [Drawing.Graphics]::FromImage($bitmap)
  try {
    $graphics.CopyFromScreen($imageRect.Left, $imageRect.Top, 0, 0, $bitmap.Size)
    $bitmap.Save("$out/windows-mermaid.png", [Drawing.Imaging.ImageFormat]::Png)
    $diagramPixels = 0
    for ($y = 0; $y -lt $bitmap.Height; $y++) {
      for ($x = 0; $x -lt $bitmap.Width; $x++) {
        $pixel = $bitmap.GetPixel($x, $y)
        if ($pixel.R -ge 170 -and $pixel.G -lt 110 -and $pixel.B -lt 90) { $diagramPixels++ }
      }
    }
    if ($diagramPixels -lt 100) { throw 'The Mermaid control did not paint the colored diagram node.' }
    Write-Host 'PASS: The packaged Windows app renders a visible Mermaid diagram.'
  } finally { $graphics.Dispose(); $bitmap.Dispose() }
} finally {
  if (!$proc.HasExited -and (!$proc.CloseMainWindow() -or !$proc.WaitForExit(5000))) {
    Stop-Process -InputObject $proc -Force
    $proc.WaitForExit()
  }
  $proc.Dispose()
}
} finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force
}
