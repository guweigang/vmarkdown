param(
    [Parameter(Mandatory)][string]$Archive,
    [string]$CaptureDirectory,
    [switch]$DocumentFlows,
    [switch]$ReviewPanel,
    [switch]$SelectionAppearance,
    [switch]$MemoryBudget
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public static class SearchProbe {
    [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr process, uint flags);
    [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW")] static extern IntPtr SendMessageTimeout(
        IntPtr window, uint message, IntPtr wparam, IntPtr lparam, uint flags, uint timeout, out IntPtr result);
    public static bool Responsive(IntPtr window) {
        return SendMessageTimeout(window, 0, IntPtr.Zero, IntPtr.Zero, 2, 1000, out _) != IntPtr.Zero;
    }
    public delegate bool ChildCallback(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr window, ChildCallback callback, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder text, int capacity);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr wparam, StringBuilder data);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll", EntryPoint="SendMessageW")] public static extern IntPtr Message(IntPtr window, uint message, IntPtr wparam, IntPtr data);
    [DllImport("user32.dll", EntryPoint="PostMessageW")] public static extern bool Post(IntPtr window, uint message, IntPtr wparam, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(ChildCallback callback, IntPtr data);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr window, uint command);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr dialog, int id);
    [DllImport("user32.dll", EntryPoint="SendMessageW", CharSet=CharSet.Unicode)] public static extern IntPtr PutText(IntPtr window, uint message, IntPtr wparam, string text);
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread, ref ThreadInfo info);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, IntPtr process);
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr window, int x, int y, int width, int height, bool repaint);
    [DllImport("user32.dll")] static extern IntPtr GetMenu(IntPtr window);
    [DllImport("user32.dll")] static extern IntPtr GetSubMenu(IntPtr menu, int position);
    [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr menu);
    [DllImport("user32.dll")] static extern uint GetMenuItemID(IntPtr menu, int position);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetMenuString(IntPtr menu, uint item, StringBuilder text, int capacity, uint flags);
    static int MenuPosition(IntPtr menu, string title) {
        for (var i = 0; i < GetMenuItemCount(menu); i++) {
            var caption = new StringBuilder(128);
            GetMenuString(menu, (uint)i, caption, caption.Capacity, 0x400);
            if (caption.ToString().Replace("&", "").Split('\t')[0] == title) return i;
        }
        return -1;
    }
    public static bool SetAppearance(IntPtr window, string title) {
        return ActivateMenu(window, "Appearance", title);
    }
    public static bool OpenContextMenu(IntPtr window) {
        if (!GetWindowRect(window, out var rect)) return false;
        int x = (rect.Left + rect.Right) / 2;
        int y = (rect.Top + rect.Bottom) / 2;
        return Post(window, 0x007b, window, (IntPtr)((y << 16) | (x & 0xffff)));
    }
    static IntPtr FindMenu(IntPtr window, string[] sections, int count) {
        var menu = GetMenu(window);
        for (var i = 0; i < count; i++) {
            var position = MenuPosition(menu, sections[i]);
            if (position < 0) return IntPtr.Zero;
            menu = GetSubMenu(menu, position);
        }
        return menu;
    }
    public static bool HasMenu(IntPtr window, string section, string title) {
        return MenuPosition(FindMenu(window, new[] { section }, 1), title) >= 0;
    }
    public static bool ActivateMenu(IntPtr window, params string[] sections) {
        var menu = FindMenu(window, sections, sections.Length - 1);
        var position = MenuPosition(menu, sections[sections.Length - 1]);
        if (position < 0) return false;
        Message(window, 0x0111, (IntPtr)GetMenuItemID(menu, position), IntPtr.Zero);
        return true;
    }
    public static IntPtr OwnedDialog(IntPtr root) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((window, data) => {
            if (!IsWindowVisible(window) || GetWindow(window, 4) != root) return true;
            var name = new StringBuilder(32);
            GetClassName(window, name, name.Capacity);
            if (name.ToString() != "#32770") return true;
            found = window;
            return false;
        }, IntPtr.Zero);
        return found;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct ThreadInfo {
        public uint size, flags;
        public IntPtr active, focus, capture, menu, moveSize, caret;
        public int left, top, right, bottom;
    }
    public static IntPtr Focus(IntPtr window) {
        var info = new ThreadInfo { size = (uint)Marshal.SizeOf<ThreadInfo>() };
        return GetGUIThreadInfo(GetWindowThreadProcessId(window, IntPtr.Zero), ref info) ? info.focus : IntPtr.Zero;
    }
    public static bool InMenu(IntPtr window) {
        var info = new ThreadInfo { size = (uint)Marshal.SizeOf<ThreadInfo>() };
        return GetGUIThreadInfo(GetWindowThreadProcessId(window, IntPtr.Zero), ref info)
            && (info.flags & 0x14) != 0;
    }
    public static string Text(IntPtr window) {
        var text = new StringBuilder(2048);
        SendMessage(window, 0x000D, (IntPtr)text.Capacity, text);
        return text.ToString();
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Point { public int X, Y; }
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point point);
    public static string Hit(int x, int y) {
        var window = WindowFromPoint(new Point { X = x, Y = y });
        var name = new StringBuilder(128);
        GetClassName(window, name, name.Capacity);
        return window + " " + name + " " + Text(window);
    }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr GetProp(IntPtr window, string name);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr window, ref Point point);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr WindowStyle(IntPtr window, int index);
    [StructLayout(LayoutKind.Sequential)] struct ScrollBar {
        public uint Size;
        public Rect Bounds;
        public int Button, ThumbTop, ThumbBottom, Reserved;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst=6)] public uint[] State;
    }
    [DllImport("user32.dll")] static extern bool GetScrollBarInfo(IntPtr window, int id, ref ScrollBar scroll);
    public static Rect VerticalBar(IntPtr window) {
        var scroll = new ScrollBar { Size = (uint)Marshal.SizeOf<ScrollBar>() };
        return GetScrollBarInfo(window, -5, ref scroll) && (scroll.State[0] & 0x18000) == 0
            ? scroll.Bounds : new Rect();
    }
    public static Rect VerticalThumb(IntPtr window) {
        var scroll = new ScrollBar { Size = (uint)Marshal.SizeOf<ScrollBar>() };
        if (!GetScrollBarInfo(window, -5, ref scroll) || scroll.ThumbBottom <= scroll.ThumbTop)
            return new Rect();
        return new Rect { Left=scroll.Bounds.Left, Right=scroll.Bounds.Right,
            Top=scroll.Bounds.Top + scroll.ThumbTop, Bottom=scroll.Bounds.Top + scroll.ThumbBottom };
    }
    public static IntPtr CanvasWindow(IntPtr root) {
        IntPtr viewport = IntPtr.Zero;
        EnumChildWindows(root, (window, data) => {
            if (!IsWindowVisible(window) || GetProp(window, "UI2DocumentPresentedOffset") == IntPtr.Zero)
                return true;
            viewport = window;
            return false;
        }, IntPtr.Zero);
        return viewport;
    }
    public static Rect ClientBounds(IntPtr window) {
        Point origin = new Point();
        if (!GetClientRect(window, out var area) || !ClientToScreen(window, ref origin)) return new Rect();
        return new Rect { Left = origin.X, Top = origin.Y, Right = origin.X + area.Right, Bottom = origin.Y + area.Bottom };
    }
    public static Rect CanvasBounds(IntPtr root) {
        IntPtr viewport = CanvasWindow(root);
        Point origin = new Point();
        if (viewport == IntPtr.Zero || !GetClientRect(viewport, out var area) ||
            !ClientToScreen(viewport, ref origin))
            return new Rect();
        return new Rect { Left = origin.X, Top = origin.Y, Right = origin.X + area.Right, Bottom = origin.Y + area.Bottom };
    }
    public static IntPtr Find(IntPtr root, string className, string text) {
        return Find(root, className, text, false);
    }
    public static IntPtr Find(IntPtr root, string className, string text, bool exact) {
        return Find(root, className, text, exact, int.MaxValue);
    }
    public static IntPtr FindHeaderTab(IntPtr root, string title) {
        if (!GetWindowRect(root, out var rootBounds)) return IntPtr.Zero;
        return Find(root, "UI2Container", title, true, rootBounds.Top + 100);
    }
    private static IntPtr Find(IntPtr root, string className, string text, bool exact, int maxTop) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(root, (window, data) => {
            var name = new StringBuilder(128);
            GetClassName(window, name, name.Capacity);
            if (IsWindowVisible(window) && name.ToString().Equals(className, StringComparison.OrdinalIgnoreCase)) {
                if (maxTop != int.MaxValue && (!GetWindowRect(window, out var bounds) || bounds.Top >= maxTop))
                    return true;
                string caption = Text(window);
                if (exact ? caption == text : caption.Contains(text)) { found = window; return false; }
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
'@

function Test-CanvasPaint([IntPtr]$Root, [switch]$Highlight) {
    $area = [SearchProbe]::CanvasBounds($Root)
    $width = $area.Right - $area.Left
    $height = $area.Bottom - $area.Top
    if ($width -lt 40 -or $height -lt 40) { return $false }
    $image = [Drawing.Bitmap]::new($width, $height)
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $graphics.CopyFromScreen($area.Left, $area.Top, 0, 0, $image.Size)
        $background = $image.GetPixel(5, 5)
        $dark = ($background.R + $background.G + $background.B) -lt 360
        $count = 0
        for ($y = 8; $y -lt $height - 8; $y += 2) {
            for ($x = 20; $x -lt $width - 20; $x += 2) {
                $pixel = $image.GetPixel($x, $y)
                $rgb = $pixel.ToArgb() -band 0xffffff
                $intensity = $pixel.R + $pixel.G + $pixel.B
                $match = if ($Highlight) { $rgb -in (0xffe391, 0x665020) }
                    elseif ($dark) { $intensity -gt 480 } else { $intensity -lt 285 }
                if ($match) {
                    $count++
                    if ($count -ge 24) { return $true }
                }
            }
        }
        return $false
    } finally { $graphics.Dispose(); $image.Dispose() }
}

function Wait-Until([scriptblock]$Condition, [string]$Failure) {
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
        $value = & $Condition
        if ($value -is [IntPtr]) {
            if ($value -ne [IntPtr]::Zero) { return $value }
        } elseif ($value) { return $value }
        Start-Sleep -Milliseconds 150
    } while ([DateTime]::UtcNow -lt $deadline)
    throw $Failure
}

function Test-DocumentFlows($Executable, $Scratch) {
    $profile = (New-Item -ItemType Directory "$Scratch/doc-profile").FullName
    $fixture = Join-Path $Scratch '打开验证.md'
    $original = "# File audit`n`nOriginal paragraph."
    $saved = $original + ' 中文 0.3.0.'
    $original | Set-Content -LiteralPath $fixture -Encoding utf8NoBOM -NoNewline
    $proc = Start-Process $Executable -Environment @{APPDATA=$profile} -PassThru
    try {
        $root = Wait-Until {
            $proc.Refresh()
            if (!$proc.HasExited) { $proc.MainWindowHandle }
        } 'A new Windows window did not appear.'
        [void][SearchProbe]::SetForegroundWindow($root)
        [Windows.Forms.SendKeys]::SendWait('^w')
        $open = Wait-Until { [SearchProbe]::Find($root, 'BUTTON', 'Open…', $true) } 'Closing the blank tab did not show the welcome Open button.'
        [void][SearchProbe]::Post($open, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
        $picker = Wait-Until { [SearchProbe]::OwnedDialog($root) } 'The welcome Open button did not open the native file picker.'
        [void][SearchProbe]::SetForegroundWindow($picker)
        Set-Clipboard -Value $fixture
        [Windows.Forms.SendKeys]::SendWait('%n')
        [Windows.Forms.SendKeys]::SendWait('^a')
        [Windows.Forms.SendKeys]::SendWait('^v')
        [Windows.Forms.SendKeys]::SendWait('{ENTER}')
        [void](Wait-Until { $proc.Refresh(); $proc.MainWindowTitle.StartsWith('打开验证.md') } 'The file picker did not open the selected Markdown in a tab.')
        Write-Host 'PASS: Welcome Open opens a Unicode Markdown filename through the native file picker.'

        [void][SearchProbe]::SetForegroundWindow($root)
        [Windows.Forms.SendKeys]::SendWait('^3')
        $source = Wait-Until {
            $h = [SearchProbe]::Focus($root)
            if ([SearchProbe]::Text($h).Contains('Original paragraph.')) { $h }
        } 'Source did not receive focus after Ctrl+3.'
        [void][SearchProbe]::Message($source, 0x00B1, [IntPtr]::Zero, [IntPtr](-1))
        [void][SearchProbe]::PutText($source, 0x00C2, [IntPtr]1, $saved)
        [void][SearchProbe]::Post($root, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
        $prompt = Wait-Until { [SearchProbe]::OwnedDialog($root) } 'Closing the dirty window did not ask before discarding changes.'
        $keep = [SearchProbe]::GetDlgItem($prompt, 7)
        if ($keep -eq [IntPtr]::Zero) { throw 'The discard confirmation had no No button.' }
        [void][SearchProbe]::Message($keep, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
        [void](Wait-Until {
            !$proc.HasExited -and [SearchProbe]::OwnedDialog($root) -eq [IntPtr]::Zero -and
                [SearchProbe]::Text($source).Contains('中文 0.3.0.')
        } 'Cancelling close did not preserve the unsaved edit.')
        if ((Get-Content -LiteralPath $fixture -Raw) -ne $original) { throw 'Cancelling close wrote the edit to disk.' }

        [void][SearchProbe]::SetForegroundWindow($root)
        [Windows.Forms.SendKeys]::SendWait('^s')
        $saveError = [SearchProbe]::Find($root, 'STATIC', 'Could not save the file')
        if ($saveError -ne [IntPtr]::Zero) { throw [SearchProbe]::Text($saveError) }
        [void](Wait-Until { (Get-Content -LiteralPath $fixture -Raw).Replace("`r`n", "`n") -eq $saved } 'Ctrl+S did not save the exact Unicode edit and ordinary periods.')
        [Windows.Forms.SendKeys]::SendWait('^w')
        [void](Wait-Until { [SearchProbe]::Find($root, 'BUTTON', 'Open…', $true) } 'The saved tab did not close.')
        if (![SearchProbe]::ActivateMenu($root, 'File', 'Open Recent', '打开验证.md')) { throw 'The saved document was absent from Open Recent.' }
        [void](Wait-Until { $proc.Refresh(); $proc.MainWindowTitle.StartsWith('打开验证.md') } 'Open Recent did not reopen the saved tab.')
        Write-Host 'PASS: The dirty window asks before closing. Cancel preserves the edit, and saving and reopening preserve the file.'

        if (![SearchProbe]::ActivateMenu($root, 'Language', '简体中文')) { throw 'The Chinese language menu was missing.' }
        [void](Wait-Until {
            [SearchProbe]::HasMenu($root, '视图', '浏览') -and
                [SearchProbe]::Find($root, 'UI2Container', '浏览', $true) -ne [IntPtr]::Zero
        } 'The Chinese footer and View menu did not update together.')
        [Windows.Forms.SendKeys]::SendWait('^3')
        [void](Wait-Until { [SearchProbe]::Text([SearchProbe]::Focus($root)).Contains('# File audit') } 'Ctrl+3 did not go to Source in Chinese.')
        [Windows.Forms.SendKeys]::SendWait('^2')
        [void](Wait-Until { (Test-CanvasPaint $root) } 'Ctrl+2 did not show rendered content in Chinese.')
        if (![SearchProbe]::ActivateMenu($root, '语言', 'English')) { throw 'The English language menu was missing.' }
        [void](Wait-Until {
            [SearchProbe]::HasMenu($root, 'View', 'Read') -and
                [SearchProbe]::Find($root, 'UI2Container', 'Read', $true) -ne [IntPtr]::Zero
        } 'The English footer and View menu did not update together.')
        Write-Host 'PASS: Windows updates the footer and native View menu when switching Chinese and English.'

        [Windows.Forms.SendKeys]::SendWait('^t')
        [void](Wait-Until { $proc.Refresh(); $proc.MainWindowTitle.StartsWith('Untitled') } 'Ctrl+T did not create a second tab.')
        $tab = Wait-Until { [SearchProbe]::FindHeaderTab($root, '打开验证.md') } 'The previous file tab was missing.'
        if (![SearchProbe]::OpenContextMenu($tab)) { throw 'Could not invoke the file tab context menu.' }
        [void](Wait-Until { [SearchProbe]::InMenu($root) } 'Windows did not show the native tab context menu.')
        [Windows.Forms.SendKeys]::SendWait('{DOWN 2}')
        [Windows.Forms.SendKeys]::SendWait('{ENTER}')
        [void](Wait-Until {
            $proc.Refresh()
            $proc.MainWindowTitle.StartsWith('打开验证.md') -and
                [SearchProbe]::Find($root, 'UI2Container', 'Untitled', $true) -eq [IntPtr]::Zero
        } "Close Other Tabs did not keep the clicked tab. Window title: $($proc.MainWindowTitle)")
        Write-Host 'PASS: The Windows tab context menu applies Close Other Tabs to the clicked tab.'

        if (![SearchProbe]::ActivateMenu($root, 'Review', 'Set Reviewer Name')) { throw 'Set Reviewer Name was missing.' }
        $reviewer = Wait-Until {
            $h = [SearchProbe]::Focus($root)
            if ($h -ne [IntPtr]::Zero -and [SearchProbe]::Text($h) -ne '') { $h }
        } 'The reviewer name field did not receive focus.'
        [void][SearchProbe]::Message($reviewer, 0x00B1, [IntPtr]::Zero, [IntPtr](-1))
        [void][SearchProbe]::PutText($reviewer, 0x00C2, [IntPtr]1, 'Windows 审阅者')
        [Windows.Forms.SendKeys]::SendWait('{ENTER}')
        $preferences = Join-Path $profile 'vmd/preferences.json'
        [void](Wait-Until {
            (Get-Content -LiteralPath $preferences -Raw | ConvertFrom-Json).review_author -eq 'Windows 审阅者'
        } 'Windows did not persist the Unicode reviewer name.')

        [Windows.Forms.SendKeys]::SendWait('^3')
        $source = Wait-Until {
            $h = [SearchProbe]::Focus($root)
            if ([SearchProbe]::Text($h).Contains('# File audit')) { $h }
        } 'Source did not restore focus before starting review.'
        $end = [SearchProbe]::Text($source).Length
        [void][SearchProbe]::Message($source, 0x00B1, [IntPtr]$end, [IntPtr]$end)
        if (![SearchProbe]::ActivateMenu($root, 'Review', 'Track Changes')) { throw 'Track Changes was missing.' }
        $editor = Wait-Until {
            $h = [SearchProbe]::Focus($root)
            $text = [SearchProbe]::Text($h)
            if ($text.StartsWith('Original paragraph.') -and $text.Contains('中文 0.3.0.')) { $h }
        } 'Track Changes did not enter Edit at the selected paragraph.'
        $end = [SearchProbe]::Text($editor).Length
        [void][SearchProbe]::Message($editor, 0x00B1, [IntPtr]$end, [IntPtr]$end)
        [void][SearchProbe]::PutText($editor, 0x00C2, [IntPtr]1, ' Reviewed.')
        if (![SearchProbe]::ActivateMenu($root, 'Review', 'Show Review')) { throw 'Show Review was missing.' }
        $accept = Wait-Until { [SearchProbe]::Find($root, 'BUTTON', 'Accept', $true) } 'The tracked edit did not appear as a pending revision.'
        $review = Get-Content -LiteralPath "$fixture.review.json" -Raw | ConvertFrom-Json
        if ($review.entries[0].author -ne 'Windows 审阅者') { throw 'The revision did not use the configured reviewer name.' }
        if ((Get-Content -LiteralPath $fixture -Raw).Replace("`r`n", "`n") -ne $saved) { throw 'Pending review wrote directly to the Markdown file.' }
        [void][SearchProbe]::Message($accept, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
        [void](Wait-Until { (Get-Content -LiteralPath $fixture -Raw).Replace("`r`n", "`n") -eq ($saved + ' Reviewed.') } 'Accept did not write the tracked change to the Markdown file.')
        Write-Host 'PASS: A pending Windows revision leaves Markdown intact until accepted.'
    } finally {
        if (!$proc.HasExited -and (!$proc.CloseMainWindow() -or !$proc.WaitForExit(5000))) {
            Stop-Process -InputObject $proc -Force
            $proc.WaitForExit()
        }
        $proc.Dispose()
    }
}

function Test-ContinuousEdit($Executable, $Scratch) {
    $profile = (New-Item -ItemType Directory "$Scratch/burst-profile").FullName
    $fixture = Join-Path $Scratch 'Rapid typing.md'
    $body = 'Typing anchor before body.'
    "# Rapid typing`n`n$body" | Set-Content -LiteralPath $fixture -Encoding utf8NoBOM
    1..150 | ForEach-Object { "`n## Section $_`n`nA paragraph with ordinary text and **formatted text**." } |
        Add-Content -LiteralPath $fixture -Encoding utf8NoBOM
    $proc = Start-Process $Executable -ArgumentList ('"' + $fixture + '"') -Environment @{APPDATA=$profile} -PassThru
    try {
        $root = Wait-Until {
            $proc.Refresh()
            if ($proc.MainWindowTitle.StartsWith('Rapid typing.md')) { $proc.MainWindowHandle }
        } 'The typing benchmark document did not open.'
        [void][SearchProbe]::SetForegroundWindow($root)
        [Windows.Forms.SendKeys]::SendWait('^3')
        $source = Wait-Until {
            $h = [SearchProbe]::Focus($root)
            if ([SearchProbe]::Text($h).Contains($body)) { $h }
        } 'Source did not focus for the typing benchmark.'
        $position = [SearchProbe]::Text($source).IndexOf($body) + $body.Length
        [void][SearchProbe]::Message($source, 0x00B1, [IntPtr]$position, [IntPtr]$position)
        [Windows.Forms.SendKeys]::SendWait('^1')
        $editor = Wait-Until {
            $h = [SearchProbe]::Focus($root)
            if ([SearchProbe]::Text($h) -eq $body) { $h }
        } 'Edit did not focus the paragraph at the Source caret.'
        $samples = @(1..90 | ForEach-Object {
            $timer = [Diagnostics.Stopwatch]::StartNew()
            [void][SearchProbe]::PutText($editor, 0x00C2, [IntPtr]1, 'x')
            $timer.Elapsed.TotalMilliseconds
        } | Sort-Object)
        $expected = $body + ('x' * 90)
        if ([SearchProbe]::Text($editor) -ne $expected) { throw 'The native editor lost or reordered rapid input.' }
        [void][SearchProbe]::Message($editor, 0x010D, [IntPtr]::Zero, [IntPtr]::Zero)
        [void][SearchProbe]::PutText($editor, 0x00C2, [IntPtr]1, '中文')
        [void][SearchProbe]::Message($editor, 0x010E, [IntPtr]::Zero, [IntPtr]::Zero)
        [Windows.Forms.SendKeys]::SendWait('^3')
        [void](Wait-Until { [SearchProbe]::Text([SearchProbe]::Focus($root)).Contains($expected + '中文') } 'The committed composition text did not reach Source.')
        [Windows.Forms.SendKeys]::SendWait('^s')
        [void](Wait-Until { (Get-Content -LiteralPath $fixture -Raw).Contains($expected + '中文') } 'Saving did not include the typing burst and its committed text.')
        Write-Host ("PASS: 90 Windows rendered edits and a composition commit saved in order. Native input-handler P95 {0:F1} ms." -f $samples[85])
    } finally {
        if (!$proc.HasExited -and (!$proc.CloseMainWindow() -or !$proc.WaitForExit(5000))) {
            Stop-Process -InputObject $proc -Force
            $proc.WaitForExit()
        }
        $proc.Dispose()
    }
}

function Get-SearchBounds([IntPtr]$Handle) {
    $rect = New-Object SearchProbe+Rect
    if (![SearchProbe]::GetWindowRect($Handle, [ref]$rect)) { throw 'Could not locate a search control.' }
    return $rect
}

function Assert-ResultPixels($Bitmap, $Window, $Row, $Theme, $Selected) {
    $matchColor = if ($Theme -eq 'Light') { 0xffe391 } else { 0x665020 }
    $selectedColor = if ($Theme -eq 'Light') { 0x005fb8 } else { 0x60cdff }
    $left = $Row.Left - $Window.Left
    $top = $Row.Top - $Window.Top
    $right = $Row.Right - $Window.Left
    $bottom = $Row.Bottom - $Window.Top
    $matchPixels = $borderPixels = 0
    $matchLeft = $right
    $matchRight = $left
    $matchTop = $bottom
    $matchBottom = $top
    for ($y = $top; $y -lt $bottom; $y++) {
        for ($x = $left; $x -lt $right; $x++) {
            $p = $Bitmap.GetPixel($x, $y)
            $rgb = $p.ToArgb() -band 0xffffff
            if ($rgb -eq $selectedColor) { $borderPixels++ }
            if ($rgb -eq $matchColor) {
                $matchPixels++
                $matchLeft = [Math]::Min($matchLeft, $x)
                $matchRight = [Math]::Max($matchRight, $x)
                $matchTop = [Math]::Min($matchTop, $y)
                $matchBottom = [Math]::Max($matchBottom, $y)
            }
        }
    }
    if ($matchPixels -lt 25) { throw "$Theme result has no visible keyword background." }
    if (($Selected -and $borderPixels -lt 25) -or (!$Selected -and $borderPixels -ge 25)) {
        throw "$Theme row has the wrong selection border (selected = $Selected, pixels = $borderPixels)."
    }
    $ink = 0
    for ($y = $matchTop + 2; $y -le $matchBottom - 2; $y++) {
        for ($x = $matchLeft + 2; $x -le $matchRight - 2; $x++) {
            $p = $Bitmap.GetPixel($x, $y)
            $brightness = (3 * $p.R + 6 * $p.G + $p.B) / 10
            if (($Theme -eq 'Light' -and $brightness -lt 95) -or ($Theme -eq 'Dark' -and $brightness -gt 160)) { $ink++ }
        }
    }
    if ($ink -lt 12) { throw "$Theme keyword background does not contain readable text." }
}

function Test-SearchPaint($Root, $Theme, $SecondSelected, $Path) {
    $window = Get-SearchBounds $Root
    $first = Get-SearchBounds ([SearchProbe]::Find($Root, 'UI2Container', '第一条队列任务'))
    $second = Get-SearchBounds ([SearchProbe]::Find($Root, 'UI2Container', '第二条队列任务'))
    $bitmap = [Drawing.Bitmap]::new($window.Right - $window.Left, $window.Bottom - $window.Top)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CopyFromScreen($window.Left, $window.Top, 0, 0, $bitmap.Size)
        if ($Path) { $bitmap.Save($Path, [Drawing.Imaging.ImageFormat]::Png) }
        Assert-ResultPixels $bitmap $window $first $Theme (!$SecondSelected)
        Assert-ResultPixels $bitmap $window $second $Theme $SecondSelected
    } finally {
        $graphics.Dispose()
        $bitmap.Dispose()
    }
}


function Test-ReviewPanel($Executable, $Scratch, $CaptureDirectory) {
    $workspace = (New-Item -ItemType Directory "$Scratch/Design workspace").FullName
    $nested = (New-Item -ItemType Directory "$workspace/Notes").FullName
    $profile = (New-Item -ItemType Directory "$Scratch/review-profile/vmd").Parent.FullName
    '{"language":"english"}' | Set-Content "$profile/vmd/preferences.json" -Encoding utf8NoBOM
    $fixture = Join-Path $nested 'Review.md'
    $other = Join-Path $workspace 'Overview.md'
    $source = "# Design review`n`nThe project uses a local cache for quick navigation.`n`nKeep the document readable while reviewing changes."
    [IO.File]::WriteAllText($fixture, $source)
    [IO.File]::WriteAllText($other, "# Overview")
    $hash = (Get-FileHash -LiteralPath $fixture -Algorithm SHA256).Hash.ToLowerInvariant()
    $definitions = @(
        @{ id = 'change'; kind = 1; exact = 'local cache'; author = 'Alice'; replacement = 'shared cache'; message = '' },
        @{ id = 'note'; kind = 0; exact = 'quick navigation'; author = 'Morgan'; replacement = ''; message = 'Could we document how this behaves offline?' },
        @{ id = 'mark'; kind = 3; exact = 'Keep the document readable'; author = 'Alice'; replacement = ''; message = '' }
    )
    $entries = foreach ($entry in $definitions) {
        $exact = $entry.exact
        $start = $source.IndexOf($exact)
        $entry.Remove('exact')
        $entry.state = 0
        $entry.anchor = @{ start = $start; exact = $exact; base = $hash }
        $entry.replies = @()
        $entry
    }
    @{ version = 1; entries = @($entries) } | ConvertTo-Json -Depth 6 |
        Set-Content -LiteralPath "$fixture.review.json" -Encoding utf8NoBOM

    $arguments = '"' + $workspace + '" "' + $other + '" "' + $fixture + '"'
    $proc = Start-Process $Executable -ArgumentList $arguments -Environment @{APPDATA=$profile} -PassThru
    try {
        $root = Wait-Until {
            $proc.Refresh()
            if ($proc.MainWindowTitle.StartsWith('Review.md')) { $proc.MainWindowHandle }
        } 'Review document did not open.'
        $screen = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        [void][SearchProbe]::MoveWindow($root, $screen.X + 8, $screen.Y + 8,
            [Math]::Min(1160, $screen.Width - 16), [Math]::Min(760, $screen.Height - 16), $true)
        [void][SearchProbe]::SetForegroundWindow($root)
        if (![SearchProbe]::ActivateMenu($root, 'Review', 'Show Review')) { throw 'Show Review was missing.' }
        if ($CaptureDirectory) { $out = (New-Item -ItemType Directory -Force $CaptureDirectory).FullName }
        foreach ($theme in @('Light', 'Dark')) {
            if (![SearchProbe]::SetAppearance($root, $theme)) { throw "Appearance > $theme was unavailable." }
            foreach ($section in @('Changes', 'Comments', 'Marks')) {
                $target = Wait-Until {
                    $h = [SearchProbe]::Find($root, 'BUTTON', $section, $true)
                    if ($h -eq [IntPtr]::Zero -and $section -eq 'Comments') { $h = [SearchProbe]::Find($root, 'BUTTON', 'Notes', $true) }
                    $h
                } "The $section selector did not mount."
                [void][SearchProbe]::Message($target, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
                $caption = @{ Changes = 'Accept'; Comments = 'Reply'; Marks = 'Delete' }[$section]
                [void](Wait-Until { [SearchProbe]::Find($root, 'BUTTON', $caption, $true) } "The $section card did not show $caption.")
                $locate = Wait-Until { [SearchProbe]::Find($root, 'BUTTON', 'Locate', $true) } "The $section card had no valid anchor."
                $changeBounds = Get-SearchBounds ([SearchProbe]::Find($root, 'BUTTON', 'Changes', $true))
                $locateBounds = Get-SearchBounds $locate
                $author = if ($section -eq 'Comments') { 'Morgan' } else { 'Alice' }
                $authorHandle = Wait-Until { [SearchProbe]::Find($root, 'STATIC', $author, $true) } "The $author card label did not mount."
                $authorBounds = Get-SearchBounds $authorHandle
                $tab = Wait-Until { [SearchProbe]::FindHeaderTab($root, 'Review.md') } 'The active document tab did not mount.'
                $tabBounds = Get-SearchBounds $tab
                $window = Get-SearchBounds $root
                [Windows.Forms.Cursor]::Position = [Drawing.Point]::new($window.Left + 30, $window.Top + 60)
                Start-Sleep -Milliseconds 300
                $bitmap = [Drawing.Bitmap]::new($window.Right - $window.Left, $window.Bottom - $window.Top)
                $graphics = [Drawing.Graphics]::FromImage($bitmap)
                try {
                    $graphics.CopyFromScreen($window.Left, $window.Top, 0, 0, $bitmap.Size)
                    $name = "$theme-$section".ToLowerInvariant()
                    if ($out) { $bitmap.Save("$out/windows-$name.png", [Drawing.Imaging.ImageFormat]::Png) }
                    $cardColor = if ($theme -eq 'Light') { 0xffffff } else { 0x303030 }
                    $found = 0
                    for ($y = $locateBounds.Bottom - $window.Top + 3; $y -lt $locateBounds.Bottom - $window.Top + 27; $y++) {
                        for ($x = $changeBounds.Left - $window.Left + 2; $x -lt $locateBounds.Right - $window.Left; $x++) {
                            if (($bitmap.GetPixel($x, $y).ToArgb() -band 0xffffff) -eq $cardColor) { $found++ }
                        }
                    }
                    if ($found -lt 150) { throw "$theme $section lacks its painted card background ($found pixels)." }
                    foreach ($label in @($authorBounds, $tabBounds)) {
                        $ink = 0
                        for ($y = $label.Top - $window.Top + 2; $y -lt $label.Bottom - $window.Top - 2; $y++) {
                            for ($x = $label.Left - $window.Left + 5; $x -lt $label.Right - $window.Left - 15; $x++) {
                                $p = $bitmap.GetPixel($x, $y)
                                $brightness = (3 * $p.R + 6 * $p.G + $p.B) / 10
                                if (($theme -eq 'Light' -and $brightness -lt 95) -or ($theme -eq 'Dark' -and $brightness -gt 160)) { $ink++ }
                            }
                        }
                        if ($ink -lt 20) { throw "$theme $section has a mounted label that was painted over." }
                    }
                } finally {
                    $graphics.Dispose()
                    $bitmap.Dispose()
                }
                Write-Host "PASS: $theme $section draws an opaque card and exposes its actions."
            }
        }
        [void][SearchProbe]::Message($locate, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
        $pixel = [Drawing.Bitmap]::new(1, 1)
        $painter = [Drawing.Graphics]::FromImage($pixel)
        try {
            [void](Wait-Until {
                $painter.CopyFromScreen($changeBounds.Left + 6, $locateBounds.Bottom + 4, 0, 0, $pixel.Size)
                ($pixel.GetPixel(0, 0).ToArgb() -band 0xffffff) -eq 0x283b46
            } 'Locate did not give the selected mark a distinct card surface.')
        } finally {
            $painter.Dispose()
            $pixel.Dispose()
        }
    } finally {
        if (!$proc.HasExited -and (!$proc.CloseMainWindow() -or !$proc.WaitForExit(5000))) {
            Stop-Process -InputObject $proc -Force
            $proc.WaitForExit()
        }
        $proc.Dispose()
    }
}

function Get-ScreenPixel([int]$X, [int]$Y) {
    $image = [Drawing.Bitmap]::new(1, 1)
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $graphics.CopyFromScreen($X, $Y, 0, 0, $image.Size)
        return $image.GetPixel(0, 0).ToArgb() -band 0xffffff
    } finally {
        $graphics.Dispose()
        $image.Dispose()
    }
}

function Save-AppearanceFrame($Root, $Directory, $Name) {
    if (!$Directory) { return }
    $area = Get-SearchBounds $Root
    $image = [Drawing.Bitmap]::new($area.Right - $area.Left, $area.Bottom - $area.Top)
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $graphics.CopyFromScreen($area.Left, $area.Top, 0, 0, $image.Size)
        $image.Save((Join-Path $Directory "$Name.png"), [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $graphics.Dispose()
        $image.Dispose()
    }
}

function Click-Screen([int]$X, [int]$Y) {
    [void][SearchProbe]::SetCursorPos($X, $Y)
    [SearchProbe]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
    [SearchProbe]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
}

function Click-Control([IntPtr]$Handle) {
    $rect = Get-SearchBounds $Handle
    Click-Screen ([int](($rect.Left + $rect.Right) / 2)) ([int](($rect.Top + $rect.Bottom) / 2))
}

function Test-SidebarDrag($Root, [bool]$Left) {
    $before = Get-SearchBounds ([SearchProbe]::CanvasWindow($Root))
    $x = if ($Left) { $before.Left - 3 } else { $before.Right + 3 }
    $y = $before.Top + 220
    $direction = if ($Left) { 1 } else { -1 }
    [void][SearchProbe]::SetCursorPos($x, $y)
    [SearchProbe]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
    try {
        foreach ($step in @(10, 22, 34)) {
            [void][SearchProbe]::SetCursorPos(($x + $direction * $step), $y)
            Start-Sleep -Milliseconds 100
            $frame = Get-SearchBounds ([SearchProbe]::CanvasWindow($Root))
            if ($frame.Left -ne $before.Left -or $frame.Right -ne $before.Right) {
                throw 'Resizing a sidebar reflowed the document while the pointer was still dragging.'
            }
        }
    } finally {
        [SearchProbe]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
    }
    [void](Wait-Until {
        $after = Get-SearchBounds ([SearchProbe]::CanvasWindow($Root))
        if ($Left) { $after.Left -eq $before.Left + 34 } else { $after.Right -eq $before.Right - 34 }
    } "Sidebar width did not update on release (left=$Left).")
}

function Assert-DirectorySurface($Root, [bool]$Dark) {
    $window = [SearchProbe]::ClientBounds($Root)
    $canvas = Get-SearchBounds ([SearchProbe]::CanvasWindow($Root))
    $color = if ($Dark) { 0x272727 } else { 0xf5f5f5 }
    $xPositions = @(($window.Left + 2), ($window.Left + 6))
    # The sampled strips cross the title, the title/list seam and occupied rows.
    foreach ($xPos in $xPositions) {
        foreach ($dy in @(2, 8, 28, 38, 43, 47, 59, 104, 155, 205, 305, 475)) {
            if ((Get-ScreenPixel $xPos ($canvas.Top + $dy)) -ne $color) { return $false }
        }
    }
    foreach ($dy in @(4, 14, 29, 41)) {
        if ((Get-ScreenPixel ($canvas.Left - 6) ($canvas.Top + $dy)) -ne $color) { return $false }
    }
    return $true
}

function Test-SourceGutterInk([IntPtr]$Source, [int]$Margin, [int]$Row, [bool]$Dark) {
    $start = [SearchProbe]::Message($Source, 0xBB, [IntPtr]$Row, [IntPtr]::Zero).ToInt32() # EM_LINEINDEX
    if ($start -lt 0) { throw "The Source row $Row is missing." }
    $position = [SearchProbe]::Message($Source, 0xD6, [IntPtr]$start, [IntPtr]::Zero).ToInt32() # EM_POSFROMCHAR
    if ($position -eq -1) { throw "The Source row $Row has no screen position." }
    $bounds = [SearchProbe]::ClientBounds($Source)
    $y = $bounds.Top + ($position -shr 16)
    $image = [Drawing.Bitmap]::new(28, 14)
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $graphics.CopyFromScreen(($bounds.Left + $Margin - 38), $y, 0, 0, $image.Size)
        for ($dy = 0; $dy -lt $image.Height; $dy++) {
            for ($dx = 0; $dx -lt $image.Width; $dx++) {
                $pixel = $image.GetPixel($dx, $dy)
                if (($Dark -and $pixel.G -ge 105) -or (!$Dark -and $pixel.G -le 175)) {
                    return $true
                }
            }
        }
        return $false
    } finally {
        $graphics.Dispose()
        $image.Dispose()
    }
}

function Test-SourceGutter($Root, [IntPtr]$Source, [bool]$Dark, $CaptureDirectory) {
    if ([SearchProbe]::Find($Root, 'Scintilla', '') -eq $Source) {
        # SCI_GETMARGINTYPEN and SCI_GETMARGINWIDTHN on the number margin.
        if ([SearchProbe]::Message($Source, 2241, [IntPtr]::Zero, [IntPtr]::Zero).ToInt32() -ne 1 -or
            [SearchProbe]::Message($Source, 2243, [IntPtr]::Zero, [IntPtr]::Zero).ToInt32() -le 0) {
            throw 'Scintilla Source lost its line-number margin.'
        }
        return
    }
    $margin = [SearchProbe]::Message($Source, 0xD4, [IntPtr]::Zero, [IntPtr]::Zero).ToInt32() -band 0xffff # EM_GETMARGINS
    if ($margin -lt 38) { throw 'The large-file Source editor has no space for line numbers.' }
    $first = [SearchProbe]::Message($Source, 0xCE, [IntPtr]::Zero, [IntPtr]::Zero).ToInt32() # EM_GETFIRSTVISIBLELINE
    [void](Wait-Until { Test-SourceGutterInk $Source $margin $first $Dark } 'No Source line number was painted in the current theme.')
    if (!$Dark) { return }
    Save-AppearanceFrame $Root $CaptureDirectory 'dark-source-line-numbers'

    $text = [SearchProbe]::Text($Source)
    $wrapStart = $text.IndexOf('Wrap check 中文 😀', [StringComparison]::Ordinal)
    $nextStart = $text.IndexOf('After wrap check.', [StringComparison]::Ordinal)
    if ($wrapStart -lt 0 -or $nextStart -le $wrapStart) { throw 'The wrap fixture is missing in Source.' }
    $wrapRow = [SearchProbe]::Message($Source, 0xC9, [IntPtr]$wrapStart, [IntPtr]::Zero).ToInt32() # EM_LINEFROMCHAR
    $nextRow = [SearchProbe]::Message($Source, 0xC9, [IntPtr]$nextStart, [IntPtr]::Zero).ToInt32()
    if ($nextRow -le $wrapRow + 1) { throw 'The Source fixture did not soft-wrap.' }

    $continuation = $wrapRow + 1
    [void][SearchProbe]::Message($Source, 0xB6, [IntPtr]::Zero, [IntPtr]($continuation - $first)) # EM_LINESCROLL
    [void](Wait-Until {
        [SearchProbe]::Message($Source, 0xCE, [IntPtr]::Zero, [IntPtr]::Zero).ToInt32() -eq $continuation -and
            !(Test-SourceGutterInk $Source $margin $continuation $Dark) -and
            (Test-SourceGutterInk $Source $margin $nextRow $Dark)
    } 'Source line numbers were misaligned after scrolling onto a wrapped continuation.')
    Save-AppearanceFrame $Root $CaptureDirectory 'dark-source-wrapped-line-numbers'
    [void][SearchProbe]::Message($Source, 0xB6, [IntPtr]::Zero, [IntPtr]($first - $continuation))
}

function Test-SourceScrollAppearance($Root, [IntPtr]$Source, $CaptureDirectory) {
    $bar = Wait-Until {
        $bounds = [SearchProbe]::VerticalBar($Source)
        if ($bounds.Right -gt $bounds.Left) { $bounds }
    } 'The Source vertical scrollbar did not appear.'
    $trackX = $bar.Left + 2
    $trackY = $bar.Top + 150
    [void](Wait-Until {
        (Get-ScreenPixel $trackX $trackY) -eq 0x272727
    } 'The Source scrollbar was light before the first wheel event.')
    Test-SourceGutter $Root $Source $true $CaptureDirectory
    Save-AppearanceFrame $Root $CaptureDirectory 'dark-source-scrollbar-initial'

    [void][SearchProbe]::SetCursorPos([int](($bar.Left + $bar.Right) / 2), $trackY)
    foreach ($sample in 1..8) {
        Start-Sleep -Milliseconds 50
        if ((Get-ScreenPixel $trackX $trackY) -ne 0x272727) {
            throw 'Hovering the Source scrollbar restored the light track.'
        }
    }
    Save-AppearanceFrame $Root $CaptureDirectory 'dark-source-scrollbar-hover'
    $thumb = Wait-Until {
        $bounds = [SearchProbe]::VerticalThumb($Source)
        if ($bounds.Bottom -gt $bounds.Top) { $bounds }
    } 'The Source scrollbar thumb was unavailable.'
    $thumbX = [int](($thumb.Left + $thumb.Right) / 2)
    $thumbY = [int](($thumb.Top + $thumb.Bottom) / 2)
    foreach ($hoverY in @($thumbY, ($bar.Top + 6), $thumbY)) {
        [void][SearchProbe]::SetCursorPos($thumbX, $hoverY)
        Start-Sleep -Milliseconds 160
        if ((Get-ScreenPixel $trackX $trackY) -ne 0x272727 -or
            (Get-ScreenPixel $thumbX $thumbY) -gt 0xababab) {
            throw 'The dark Source scrollbar repainted in light colors over the thumb or arrow.'
        }
    }

    $sourceBounds = Get-SearchBounds $Source
    [void][SearchProbe]::SetCursorPos(($sourceBounds.Left + 90), ($sourceBounds.Top + 60))
    [SearchProbe]::mouse_event(0x0800, 0, 0, 4294967176, [UIntPtr]::Zero)
    [void](Wait-Until {
        (Get-ScreenPixel $trackX $trackY) -eq 0x272727
    } 'Scrolling Source with the wheel changed its dark scrollbar.')

    if (![SearchProbe]::SetAppearance($Root, 'Light')) { throw 'The light appearance menu was unavailable.' }
    [void](Wait-Until { (Get-ScreenPixel $trackX $trackY) -gt 0x808080 } 'The Source scrollbar did not return to light.')
    [void][SearchProbe]::SetCursorPos([int](($bar.Left + $bar.Right) / 2), $trackY)
    Start-Sleep -Milliseconds 300
    if ((Get-ScreenPixel $trackX $trackY) -le 0x808080) { throw 'Hovering the light scrollbar darkened its track.' }
    Test-SourceGutter $Root $Source $false $CaptureDirectory
    Save-AppearanceFrame $Root $CaptureDirectory 'light-source-scrollbar-hover'
    if (![SearchProbe]::SetAppearance($Root, 'Dark')) { throw 'The dark appearance menu was unavailable.' }
    [void](Wait-Until { (Get-ScreenPixel $trackX $trackY) -eq 0x272727 } 'The Source scrollbar did not switch back to dark.')
}

function Test-DarkDirectoryStartup($Executable, $Arguments, $Scratch, $CaptureDirectory) {
    $profile = (New-Item -ItemType Directory "$Scratch/appearance-cold-dark/vmd" -Force).Parent.FullName
    @{appearance='dark'; language='en'} | ConvertTo-Json |
        Set-Content "$profile/vmd/preferences.json" -Encoding utf8NoBOM
    $process = Start-Process $Executable -ArgumentList $Arguments -Environment @{APPDATA=$profile} -PassThru
    try {
        $root = Wait-Until {
            $process.Refresh()
            if ($process.MainWindowTitle.StartsWith('Visual checks.md')) { $process.MainWindowHandle }
        } 'The cold dark launch did not open the nested Markdown document.'
        [void][SearchProbe]::SetForegroundWindow($root)
        [void](Wait-Until {
            [SearchProbe]::Find($root, 'UI2Container', 'Visual checks.md', $true)
        } 'The cold dark launch did not reveal the selected file.')
        [void](Wait-Until { Assert-DirectorySurface $root $true } 'The cold dark tree opened with light strips around its title or list.')
        Save-AppearanceFrame $root $CaptureDirectory 'dark-expanded-tree-startup'
    } finally {
        if (!$process.HasExited) { Stop-Process -InputObject $process -Force; $process.WaitForExit() }
        $process.Dispose()
    }
}

function Test-TrackSwitch($Root, $CaptureDirectory) {
    $screen = [Windows.Forms.Screen]::FromHandle($Root).WorkingArea
    if (![SearchProbe]::MoveWindow($Root, $screen.X + 8, $screen.Y + 8,
            [Math]::Min($screen.Width - 16, 1100), $screen.Height - 16, $true)) {
        throw 'Could not bring the footer within the Windows work area.'
    }
    foreach ($theme in @('Dark', 'Light')) {
        if (![SearchProbe]::SetAppearance($Root, $theme)) { throw "Cannot switch Track Changes to $theme appearance." }
        $track = Wait-Until {
            [SearchProbe]::Find($Root, 'BUTTON', 'Track Changes', $true)
        } 'The footer is missing its native Track Changes button.'
        Click-Control $track
        [void](Wait-Until {
            [SearchProbe]::Focus($Root) -eq $track -and
                [SearchProbe]::Message($track, 0xF0, [IntPtr]::Zero, [IntPtr]::Zero).ToInt32() -eq 1
        } 'The footer switch did not toggle on by mouse and retain keyboard focus.')
        Save-AppearanceFrame $Root $CaptureDirectory "$($theme.ToLowerInvariant())-track-switch-on"
        [Windows.Forms.SendKeys]::SendWait(' ')
        [void](Wait-Until {
            [SearchProbe]::Message($track, 0xF0, [IntPtr]::Zero, [IntPtr]::Zero).ToInt32() -eq 0
        } 'Space did not turn Track Changes off.')
        Save-AppearanceFrame $Root $CaptureDirectory "$($theme.ToLowerInvariant())-track-switch-off"
    }
    if (![SearchProbe]::SetAppearance($Root, 'Dark')) { throw 'Cannot restore Dark appearance.' }
}

function Test-SelectionAppearance($Executable, $Scratch, $CaptureDirectory) {
    $profile = (New-Item -ItemType Directory "$Scratch/appearance-profile/vmd" -Force).Parent.FullName
    @{appearance='light'; language='en'} | ConvertTo-Json |
        Set-Content "$profile/vmd/preferences.json" -Encoding utf8NoBOM
    $folder = (New-Item -ItemType Directory "$Scratch/appearance-workspace").FullName
    $nested = (New-Item -ItemType Directory "$folder/Nested/Level two/Level three" -Force).FullName
    1..55 | ForEach-Object {
        Set-Content -LiteralPath (Join-Path $nested ("Workspace-{0:D2}.md" -f $_)) -Value '# Sample' -Encoding utf8NoBOM
    }
    $fixture = Join-Path $nested 'Visual checks.md'
    @'
Chosen words for the underline check.

```text
copy-code-check
```
'@ | Set-Content -LiteralPath $fixture -Encoding utf8NoBOM
    @('', ('Wrap check 中文 😀 ' * 22).TrimEnd(), 'After wrap check.') |
        Add-Content -LiteralPath $fixture -Encoding utf8NoBOM
    1..650 | ForEach-Object {
        if ($_ % 50 -eq 1) { "`n## Section $_" }
        "`nParagraph $_ exercises the visible document viewport with enough text to wrap after dragging either sidebar."
    } | Add-Content -LiteralPath $fixture -Encoding utf8NoBOM
    if ($CaptureDirectory) { New-Item -ItemType Directory -Force $CaptureDirectory | Out-Null }
    $arguments = '"' + $folder + '" "' + $fixture + '"'
    $proc = Start-Process $Executable -ArgumentList $arguments -Environment @{APPDATA=$profile} -PassThru
    try {
        $root = Wait-Until {
            $proc.Refresh()
            if ($proc.MainWindowTitle.StartsWith('Visual checks.md')) { $proc.MainWindowHandle }
        } 'The visual check document did not open.'
        [void][SearchProbe]::SetForegroundWindow($root)
        $canvas = Wait-Until {
            $bounds = [SearchProbe]::CanvasBounds($root)
            if ($bounds.Right -gt $bounds.Left) { $bounds }
        } 'The document canvas did not start.'
        $window = Get-SearchBounds $root
        $titleX = [int](($window.Left + $window.Right) / 2)
        $titleY = $window.Top + 16
        [void](Wait-Until { (Get-ScreenPixel $titleX $titleY) -gt 0x808080 } 'The initial caption was not light.')
        [void](Wait-Until { Assert-DirectorySurface $root $false } 'The light tree title, seam or margin retained another surface.')
        $selected = Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Visual checks.md', $true) } 'The tree did not expand and show the opened document.'
        $row = Get-SearchBounds $selected
        [void](Wait-Until { (Get-ScreenPixel ($row.Left + 2) ($row.Top + 12)) -eq 0x005fb8 } 'The file in the expanded tree was not selected in light appearance.')
        if (![SearchProbe]::SetAppearance($root, 'Dark')) { throw 'The dark appearance menu was unavailable.' }
        [void](Wait-Until { (Get-ScreenPixel $titleX $titleY) -le 0x383838 } 'The caption did not turn dark before resizing.')
        [void](Wait-Until { Assert-DirectorySurface $root $true } 'The dark tree title, seam or margin retained a light surface.')
        [void](Wait-Until { (Get-ScreenPixel ($row.Left + 2) ($row.Top + 12)) -eq 0x60cdff } 'The expanded tree selection retained the light accent.')
        if (![SearchProbe]::SetAppearance($root, 'Light')) { throw 'The light appearance menu was unavailable.' }
        [void](Wait-Until { Assert-DirectorySurface $root $false } 'Switching back to light left dark strips in the expanded tree.')
        [void](Wait-Until { (Get-ScreenPixel ($row.Left + 2) ($row.Top + 12)) -eq 0x005fb8 } 'Switching back to light left the dark selection accent.')
        Save-AppearanceFrame $root $CaptureDirectory 'light-expanded-tree'
        if (![SearchProbe]::SetAppearance($root, 'Dark')) { throw 'The dark appearance menu was unavailable.' }
        [void](Wait-Until { Assert-DirectorySurface $root $true } 'The expanded tree did not repaint on a second dark switch.')
        $after = Get-SearchBounds $root
        if ($after.Left -ne $window.Left -or $after.Top -ne $window.Top -or
            $after.Right -ne $window.Right -or $after.Bottom -ne $window.Bottom) {
            throw 'Changing appearance moved or resized the window.'
        }
        Save-AppearanceFrame $root $CaptureDirectory 'dark-directory-caption'

        $canvas = [SearchProbe]::CanvasBounds($root)
        $inset = [Math]::Min(42, [Math]::Max(8, ($canvas.Right - $canvas.Left) * 0.05))
        $x = [int]($canvas.Left + $inset + 28)
        $y = $canvas.Top + 38
        [void][SearchProbe]::SetCursorPos($x, $y)
        [SearchProbe]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
        try {
            foreach ($delta in @(18, 40, 75, 104)) {
                [void][SearchProbe]::SetCursorPos($x + $delta, $y)
                Start-Sleep -Milliseconds 35
            }
        } finally {
            [SearchProbe]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
        }
        $underline = Wait-Until {
            [SearchProbe]::Find($root, 'BUTTON', 'Underline (u)', $true)
        } 'Selecting Read text did not show the Underline action.'
        $button = Get-SearchBounds $underline
        [void](Wait-Until {
            (Get-ScreenPixel ($button.Left + 10) ($button.Top - 2)) -eq 0x373737
        } 'The Read selection actions did not paint an opaque toolbar.')
        Save-AppearanceFrame $root $CaptureDirectory 'dark-selection-actions'
        Click-Screen ([int](($button.Left + $button.Right) / 2)) ([int](($button.Top + $button.Bottom) / 2))
        [void](Wait-Until {
            if (!(Test-Path -LiteralPath "$fixture.review.json")) { return $false }
            $marks = (Get-Content -LiteralPath "$fixture.review.json" -Raw | ConvertFrom-Json).entries
            @($marks | Where-Object { $_.kind -in @(2, 'underline') -and $_.anchor.exact }).Count -eq 1
        } 'Clicking Underline did not save a review mark.')
        [void](Wait-Until {
            $box = [SearchProbe]::CanvasBounds($root)
            $sample = [Drawing.Bitmap]::new(240, 35)
            $graphics = [Drawing.Graphics]::FromImage($sample)
            try {
                $graphics.CopyFromScreen($box.Left + 20, $box.Top + 31, 0, 0, $sample.Size)
                for ($line = 0; $line -lt $sample.Height; $line++) {
                    $run = 0
                    for ($col = 0; $col -lt $sample.Width; $col++) {
                        if (($sample.GetPixel($col, $line).ToArgb() -band 0xffffff) -eq 0x8abaff) {
                            $run++
                            if ($run -ge 15) { return $true }
                        } else { $run = 0 }
                    }
                }
                return $false
            } finally {
                $graphics.Dispose()
                $sample.Dispose()
            }
        } 'The saved underline did not paint a visible line in the Read canvas.')
        Save-AppearanceFrame $root $CaptureDirectory 'dark-saved-underline'

        $canvas = [SearchProbe]::CanvasBounds($root)
        $x = [int]($canvas.Left + $inset + 28)
        $y = $canvas.Top + 38
        [void][SearchProbe]::SetCursorPos($x, $y)
        [SearchProbe]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
        try {
            foreach ($delta in @(18, 40, 75, 104)) {
                [void][SearchProbe]::SetCursorPos($x + $delta, $y)
                Start-Sleep -Milliseconds 35
            }
        } finally {
            [SearchProbe]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
        }
        $block = Wait-Until {
            [SearchProbe]::Find($root, 'BUTTON', 'Mark Block (b)', $true)
        } 'The selection did not expose Mark Block.'
        Click-Control $block
        [void](Wait-Until { [SearchProbe]::Responsive($root) } 'Mark Block stopped the Win32 message loop.')
        $mark = Wait-Until {
            $entries = (Get-Content -LiteralPath "$fixture.review.json" -Raw | ConvertFrom-Json).entries
            $entries | Where-Object { $_.kind -in @(3, 'block_mark') -and $_.anchor.exact -eq 'Chosen words for the underline check.' }
        } 'Mark Block did not save the full paragraph.'
        [void](Wait-Until {
            [SearchProbe]::Find($root, 'STATIC', 'Mark Block', $true)
        } 'The block mark did not appear in the Review panel.')
        Save-AppearanceFrame $root $CaptureDirectory 'dark-saved-block-mark'

        $copy = Wait-Until {
            [SearchProbe]::Find($root, 'UI2Container', 'Copy code', $true)
        } 'The code copy button lost its native hit target.'
        $button = Get-SearchBounds $copy
        Set-Clipboard -Value 'previous clipboard contents'
        $copyX = [int](($button.Left + $button.Right) / 2)
        $copyY = [int](($button.Top + $button.Bottom) / 2)
        Start-Sleep -Milliseconds 150
        Write-Host "Code copy target $copy at ($copyX, $copyY), actual hit $([SearchProbe]::Hit($copyX, $copyY))"
        Click-Screen $copyX $copyY
        Start-Sleep -Milliseconds 180
        $clipboard = [string](Get-Clipboard -Raw)
        Write-Host "Code copy clipboard: <$clipboard>"
        [void](Wait-Until { ([string](Get-Clipboard -Raw)).TrimEnd() -eq 'copy-code-check' } 'The code copy control did not copy the block.')
        $outline = Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Outline', $true) } 'Missing Outline tab.'
        Click-Control $outline
        [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Section 1', $true) } 'The sidebar did not switch to Outline after marking.')
        $review = Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Review', $true) } 'Missing Review tab.'
        Click-Control $review
        [void](Wait-Until { [SearchProbe]::Find($root, 'BUTTON', 'Locate', $true) } 'The sidebar did not reopen Review after marking.')

        Test-SidebarDrag $root $true
        Test-SidebarDrag $root $false
        Save-AppearanceFrame $root $CaptureDirectory 'dark-resized-sidebars'

        [Windows.Forms.SendKeys]::SendWait('^3')
        $source = Wait-Until {
            $scintilla = [SearchProbe]::Find($root, 'Scintilla', '')
            if ($scintilla -ne [IntPtr]::Zero) { $scintilla }
            else { [SearchProbe]::Find($root, 'Edit', 'Chosen words') }
        } 'Cannot find the visible Source editor.'
        $expectedSourcePrefix = "Chosen words for the underline check.`n`n" +
            '```text' + "`ncopy-code-check`n"
        [void](Wait-Until {
            [SearchProbe]::Text($source).Replace("`r`n", "`n").StartsWith($expectedSourcePrefix)
        } 'The Source editor did not preserve the original paragraph and fence line breaks.')
        Test-SourceScrollAppearance $root $source $CaptureDirectory
        [Windows.Forms.SendKeys]::SendWait('^1')
        $field = Wait-Until {
            $canvas = [SearchProbe]::CanvasBounds($root)
            if ($canvas.Right -le $canvas.Left) { return }
            Click-Screen ($canvas.Left + 75) ($canvas.Top + 38)
            [SearchProbe]::Find($root, 'Edit', 'Chosen words')
        } 'Activating a rendered paragraph did not focus its native editor.'
        if (([SearchProbe]::WindowStyle($field, -20).ToInt64() -band 0x200) -ne 0) {
            throw 'The active rendered paragraph still has a native client-edge border.'
        }
        Save-AppearanceFrame $root $CaptureDirectory 'dark-active-paragraph'
        Test-TrackSwitch $root $CaptureDirectory

        [Windows.Forms.SendKeys]::SendWait('^t')
        $empty = Wait-Until { [SearchProbe]::Find($root, 'Edit', '', $true) } 'The new blank Edit document did not start.'
        if (([SearchProbe]::WindowStyle($empty, -20).ToInt64() -band 0x200) -ne 0) {
            throw 'The blank Edit document still has a native client-edge border.'
        }
        Save-AppearanceFrame $root $CaptureDirectory 'dark-blank-editor'
        if (![SearchProbe]::SetAppearance($root, 'Light')) { throw 'The light appearance menu was unavailable.' }
        [void](Wait-Until { Assert-DirectorySurface $root $false } 'The directory pane retained dark strips after opening a new tab.')
        Save-AppearanceFrame $root $CaptureDirectory 'light-directory-caption'
        Write-Host 'PASS: Both sidebar widths commit on release, the Source scrollbar follows dark appearance, rendered editors are borderless, and the directory repaints on return to light.'
        Write-Host 'PASS: Windows caption switches without resizing, tree background follows appearance, Read selection toolbar is opaque, clicking Underline paints a persisted mark, and the code icon copies.'
    } catch {
        if ($root -and !$proc.HasExited) {
            Save-AppearanceFrame $root $CaptureDirectory 'appearance-failure'
        }
        throw
    } finally {
        if (!$proc.HasExited) { Stop-Process -InputObject $proc -Force; $proc.WaitForExit() }
        $proc.Dispose()
    }
    Test-DarkDirectoryStartup $Executable $arguments $Scratch $CaptureDirectory
    Write-Host 'PASS: Dark startup and live light/dark switches paint the expanded directory sidebar consistently.'
}

function Test-DocumentMemory($Executable, $Scratch) {
    $profile = (New-Item -ItemType Directory (Join-Path $Scratch 'memory-profile')).FullName
    $folder = (New-Item -ItemType Directory (Join-Path $Scratch 'memory-documents')).FullName
    $paths = @(foreach ($i in 1..18) {
        $path = Join-Path $folder ('Memory-{0:d2}.md' -f $i)
        $paragraph = if ($i % 2) { 'A [linked document](./Memory-02.md).' } else { 'A **styled document**.' }
        $body = "# Document $i`n`n" + ("## Section`n`nMeasured paragraph. $paragraph`n`n- Item one`n- Item two`n`n" * 700)
        [IO.File]::WriteAllText($path, $body)
        $path
    })
    $proc = Start-Process $Executable -Environment @{ APPDATA = $profile } -PassThru
    try {
        $root = Wait-Until { $proc.Refresh(); $proc.MainWindowHandle } 'The memory stress window did not open.'
        [void][SearchProbe]::SetForegroundWindow($root)
        [Windows.Forms.SendKeys]::SendWait('^w')
        $sample = {
            param($Stage, $Round)
            $proc.Refresh()
            if ($proc.HasExited) { throw "VMarkdown exited during the $Stage sample." }
            $measurement = [pscustomobject]@{
                privateMiB = [Math]::Round($proc.PrivateMemorySize64 / 1MB, 1)
                workingMiB = [Math]::Round($proc.WorkingSet64 / 1MB, 1)
                gdi = [SearchProbe]::GetGuiResources($proc.Handle, 0)
                user = [SearchProbe]::GetGuiResources($proc.Handle, 1)
            }
            Write-Host "memory $Stage round=$Round $($measurement | ConvertTo-Json -Compress)"
            $measurement
        }
        $baseline = & $sample 'start' 0
        $closed = @()
        foreach ($round in 1..4) {
            foreach ($path in $paths) {
                [void][SearchProbe]::SetForegroundWindow($root)
                [Windows.Forms.SendKeys]::SendWait('^o')
                $picker = Wait-Until { [SearchProbe]::OwnedDialog($root) } 'The native Markdown picker did not open.'
                [void][SearchProbe]::SetForegroundWindow($picker)
                Set-Clipboard -Value $path
                [Windows.Forms.SendKeys]::SendWait('%n')
                [Windows.Forms.SendKeys]::SendWait('^a')
                [Windows.Forms.SendKeys]::SendWait('^v')
                [Windows.Forms.SendKeys]::SendWait('{ENTER}')
                $name = [IO.Path]::GetFileName($path)
                [void](Wait-Until {
                    $proc.Refresh()
                    $proc.MainWindowTitle.StartsWith($name)
                } "The native picker did not open $name.")
            }
            [void][SearchProbe]::SetForegroundWindow($root)
            foreach ($mode in @('^3', '^1', '^2')) {
                [Windows.Forms.SendKeys]::SendWait($mode)
                Start-Sleep -Milliseconds 300
            }
            $openSample = & $sample 'open' $round
            if ($openSample.gdi -gt ($baseline.gdi + 1200) -or $openSample.user -gt ($baseline.user + 1200)) {
                throw 'The large document mounted too many Windows GUI resources.'
            }
            foreach ($i in 1..$paths.Count) {
                $proc.Refresh()
                $title = $proc.MainWindowTitle
                if ($title -notmatch '^Memory-\d{2}\.md') { throw "Expected a document before close $i, found window title '$title'." }
                [Windows.Forms.SendKeys]::SendWait('^w')
                [void](Wait-Until {
                    $proc.Refresh()
                    $proc.MainWindowTitle -ne $title
                } "Closing $title did not activate the next tab or welcome page.")
            }
            [void](Wait-Until { [SearchProbe]::Find($root, 'BUTTON', 'Open…', $true) } 'File tabs remained open after Ctrl+W.')
            $deadline = [DateTime]::UtcNow.AddSeconds(15)
            Start-Sleep -Seconds 4
            $proc.Refresh()
            while (!$proc.HasExited -and $proc.PrivateMemorySize64 -gt 160MB -and [DateTime]::UtcNow -lt $deadline) {
                Start-Sleep -Milliseconds 500
                $proc.Refresh()
            }
            $closed += & $sample 'closed' $round
            if ($closed[-1].privateMiB -gt 160) {
                throw 'Windows private memory did not settle after the documents closed.'
            }
        }
        if ($baseline.gdi -eq 0 -or $baseline.user -eq 0) {
            throw 'Could not read the Windows GDI and USER handle counters.'
        }
        if ($closed[-1].gdi -gt ($closed[0].gdi + 24) -or $closed[-1].user -gt ($closed[0].user + 24)) {
            throw 'Windows GUI handles grew across repeated close cycles.'
        }
        if ($closed[-1].privateMiB -gt ($closed[0].privateMiB + 96)) {
            throw 'Windows private memory continued growing across repeated close cycles.'
        }
        if (!$proc.CloseMainWindow() -or !$proc.WaitForExit(10000) -or $proc.ExitCode -ne 0) {
            throw 'VMarkdown did not exit cleanly after the memory stress test.'
        }
        Write-Host 'PASS: 72 Markdown opens and closes, three document modes, bounded GUI handles, and clean exit.'
    } finally {
        if (!$proc.HasExited) {
            Stop-Process -InputObject $proc -Force
            $proc.WaitForExit()
        }
        $proc.Dispose()
    }
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("vmd-search-" + [guid]::NewGuid())
New-Item -ItemType Directory $scratch | Out-Null
try {
    Expand-Archive -LiteralPath $Archive -DestinationPath "$scratch/extracted"
    $exe = "$scratch/extracted/VMarkdown-Desktop-windows-x64/VMarkdown-Desktop.exe"
    if ($SelectionAppearance) {
        Test-SelectionAppearance $exe $scratch $CaptureDirectory
        return
    }
    if ($MemoryBudget) {
        Test-DocumentMemory $exe $scratch
        return
    }
    if ($ReviewPanel) {
        Test-ReviewPanel $exe $scratch $CaptureDirectory
        return
    }
    if ($DocumentFlows) {
        Test-DocumentFlows $exe $scratch
        Test-ContinuousEdit $exe $scratch
        return
    }
    $folder = (New-Item -ItemType Directory "$scratch/workspace").FullName
    $profile = (New-Item -ItemType Directory "$scratch/profile").FullName
    $dirty = Join-Path $folder 'Draft.md'
    $saved = Join-Path $folder 'Saved 中文.md'
    "# Draft`n`n磁盘匹配" | Set-Content -LiteralPath $dirty -Encoding utf8NoBOM
    "# Saved`n`n磁盘匹配" | Set-Content -LiteralPath $saved -Encoding utf8NoBOM
    "# Runtime notes`n`n第一条队列任务`n第二条队列任务" | Set-Content -LiteralPath (Join-Path $folder 'Runtime notes.md') -Encoding utf8NoBOM
    1..90 | ForEach-Object { "viewport-check $_" } |
        Set-Content -LiteralPath (Join-Path $folder 'Search scrolling.md') -Encoding utf8NoBOM
    $arguments = '"' + $folder + '" "' + $dirty + '"'
    $proc = Start-Process $exe -ArgumentList $arguments -Environment @{APPDATA=$profile} -PassThru
    try {
        $root = Wait-Until { $proc.Refresh(); if ($proc.MainWindowTitle.StartsWith('Draft.md')) { $proc.MainWindowHandle } } 'Draft window did not appear.'
        [void][SearchProbe]::SetForegroundWindow($root)
        $searchButton = Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Search Workspace', $true) } 'The toolbar search button was missing.'
        [void][SearchProbe]::Message($searchButton, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
        $closeButton = Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Close', $true) } 'The toolbar search button did not show the close control.'
        [void][SearchProbe]::Message($closeButton, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
        [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Close', $true) -eq [IntPtr]::Zero } 'The close button did not dismiss search.')
        [Windows.Forms.SendKeys]::SendWait('^+f')
        [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Close', $true) } 'The shortcut did not reopen search.')
        [Windows.Forms.SendKeys]::SendWait('{ESC}')
        [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'Close', $true) -eq [IntPtr]::Zero } 'Escape did not dismiss search.')
        [Windows.Forms.SendKeys]::SendWait('^3')
        $editor = Wait-Until { $h = [SearchProbe]::Focus($root); if ($h -ne [IntPtr]::Zero -and [SearchProbe]::Text($h).Contains('磁盘匹配')) { $h } } 'Source editor did not receive focus.'
        [void][SearchProbe]::Message($editor, 0x00B1, [IntPtr]::Zero, [IntPtr](-1))
        [void][SearchProbe]::PutText($editor, 0x00C2, [IntPtr]1, "# Draft`n`n未保存匹配")
        [void](Wait-Until { [SearchProbe]::Text($editor).Contains('未保存匹配') } 'The source editor did not accept the unsaved text.')
        [Windows.Forms.SendKeys]::SendWait('^+f')
        [void](Wait-Until { [SearchProbe]::Find($root, 'STATIC', 'Search Workspace') } 'Ctrl+Shift+F did not open workspace search.')
        $query = Wait-Until { [SearchProbe]::Find($root, 'EDIT', '', $true) } 'The search input did not appear.'
        [void][SearchProbe]::PutText($query, 0x00C2, [IntPtr]1, '匹配')
        if ([SearchProbe]::Text($query) -ne '匹配') { throw 'The workspace search input did not accept the query.' }
        $hit = Wait-Until { [SearchProbe]::Find($root, 'UI2Container', '未保存匹配') } 'Unsaved text did not appear in results.'
        [void](Wait-Until { [SearchProbe]::Find($root, 'STATIC', 'Saved 中文.md') } 'The disk result was not grouped under its file.')
        [void](Wait-Until { [SearchProbe]::Find($root, 'STATIC', '2 matches') } 'Disk results for the unsaved tab were not replaced.')
        [void][SearchProbe]::Message($hit, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
        [void](Wait-Until {
            $h = [SearchProbe]::Focus($root)
            if ($h -ne [IntPtr]::Zero -and [SearchProbe]::Text($h).Contains('未保存匹配')) {
                $selection = [SearchProbe]::Message($h, 0x00B0, [IntPtr]::Zero, [IntPtr]::Zero).ToInt64()
                if (([SearchProbe]::Text($h).Substring(($selection -band 65535), ($selection -shr 16) - ($selection -band 65535))) -eq '匹配') { $h }
            }
        } 'The selected result did not focus and select its source match.')
        if (!(Get-Content -LiteralPath $dirty -Raw).Contains('磁盘匹配')) { throw 'Searching rewrote the source file.' }
        [Windows.Forms.SendKeys]::SendWait('^1')
        [void](Wait-Until { $h = [SearchProbe]::Focus($root); if ([SearchProbe]::Text($h) -eq '未保存匹配') { $h } } 'Rendered Edit did not receive focus.')
        [Windows.Forms.SendKeys]::SendWait('^+f')
        [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', '磁盘匹配') } 'The Edit search did not return both files.')
        [Windows.Forms.SendKeys]::SendWait('{DOWN}{UP}{ENTER}')
        [void](Wait-Until {
            $h = [SearchProbe]::Focus($root)
            if ([SearchProbe]::Text($h) -eq '未保存匹配') {
                $selection = [SearchProbe]::Message($h, 0x00B0, [IntPtr]::Zero, [IntPtr]::Zero).ToInt64()
                if (($selection -band 65535) -eq 3 -and ($selection -shr 16) -eq 5) { $h }
            }
        } 'Searching from Edit switched modes or failed to highlight the rendered match.')
        $visual = [SearchProbe]::Focus($root)
        [void][SearchProbe]::Message($visual, 0x00B1, [IntPtr]5, [IntPtr]5)
        [void][SearchProbe]::PutText($visual, 0x00C2, [IntPtr]1, '字')
        [void](Wait-Until {
            [SearchProbe]::Text([SearchProbe]::Focus($root)) -eq '未保存匹配字'
        } 'The rendered paragraph did not accept the edit.')
        [Windows.Forms.SendKeys]::SendWait('^z')
        [void](Wait-Until {
            [SearchProbe]::Text([SearchProbe]::Focus($root)) -eq '未保存匹配'
        } 'Undo did not restore the rendered paragraph.')
        Write-Host 'PASS: A literal Chinese paragraph edit and undo work in rendered Edit.'
        [Windows.Forms.SendKeys]::SendWait('^2')
        [Windows.Forms.SendKeys]::SendWait('^+f')
        [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', '磁盘匹配') } 'The cross-file match was unavailable in Read.')
        [Windows.Forms.SendKeys]::SendWait('{DOWN}{ENTER}')
        [void](Wait-Until {
            $proc.Refresh()
            $proc.MainWindowTitle.StartsWith('Saved 中文.md') -and (Test-CanvasPaint $root -Highlight)
        } 'Read search did not open a new tab with the rendered result.')
        Write-Host 'PASS: Workspace search accepts arrows, Enter and Escape, preserves Source, Edit and Read, and selects the matching text.'
        if ($CaptureDirectory) {
            $out = (New-Item -ItemType Directory -Force $CaptureDirectory).FullName
            $screen = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
            if (![SearchProbe]::MoveWindow($root, $screen.X + 8, $screen.Y + 8,
                    [Math]::Min(1080, $screen.Width - 16), [Math]::Min(760, $screen.Height - 16), $true)) {
                throw 'Could not position the window for search captures.'
            }
            [Windows.Forms.SendKeys]::SendWait('^+f')
            $search = Wait-Until {
                $h = [SearchProbe]::Focus($root)
                if ([SearchProbe]::Text($h) -eq '匹配') { $h }
            } 'The search query did not receive focus.'
            [void][SearchProbe]::Message($search, 0x00B1, [IntPtr]::Zero, [IntPtr](-1))
            [void][SearchProbe]::PutText($search, 0x00C2, [IntPtr]1, '队列')
            [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', '第二条队列任务') } 'The 队列 results were not shown.')
            foreach ($theme in @('Light', 'Dark')) {
                if (![SearchProbe]::SetAppearance($root, $theme)) { throw "Appearance > $theme was unavailable." }
                [void][SearchProbe]::SetForegroundWindow($root)
                $name = $theme.ToLowerInvariant()
                Start-Sleep -Milliseconds 400
                Test-SearchPaint $root $theme $false "$out/search-$name-first.png"
                [Windows.Forms.SendKeys]::SendWait('{DOWN}')
                Start-Sleep -Milliseconds 350
                Test-SearchPaint $root $theme $true "$out/search-$name-second.png"
                [Windows.Forms.SendKeys]::SendWait('{UP}')
                Start-Sleep -Milliseconds 350
                Test-SearchPaint $root $theme $false $null
                Write-Host "PASS: $theme search renders readable 队列 highlights and a distinct selection border moved by Down and Up."
            }
            $search = Wait-Until { [SearchProbe]::Find($root, 'EDIT', '队列', $true) } 'The search field no longer contained the previous query after theme changes.'
            [void][SearchProbe]::Message($search, 0x00B1, [IntPtr]::Zero, [IntPtr](-1))
            [void][SearchProbe]::PutText($search, 0x00C2, [IntPtr]1, 'viewport-check')
            if ([SearchProbe]::Text($search) -ne 'viewport-check') { throw 'The native search field did not accept the long-list query.' }
            [void](Wait-Until { [SearchProbe]::Find($root, 'STATIC', '90 matches') } 'The long search result list did not load.')
            [Windows.Forms.SendKeys]::SendWait('{DOWN 50}')
            [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', 'viewport-check 51') } 'Keyboard navigation did not mount the selected result.')
            [Windows.Forms.SendKeys]::SendWait('{ENTER}')
            [void](Wait-Until {
                $proc.Refresh()
                $proc.MainWindowTitle.StartsWith('Search scrolling.md')
            } 'The highlighted result beyond the initially mounted rows did not open.')
            Write-Host 'PASS: Search scrolls to and opens a hit beyond the initially mounted rows.'
        }
    } finally {
        if (!$proc.HasExited -and (!$proc.CloseMainWindow() -or !$proc.WaitForExit(5000))) {
            Stop-Process -InputObject $proc -Force
            $proc.WaitForExit()
        }
        $proc.Dispose()
    }
} finally {
    try { Remove-Item -LiteralPath $scratch -Recurse -Force } catch { Write-Warning $_ }
}
