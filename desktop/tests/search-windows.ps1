param([Parameter(Mandatory)][string]$Archive)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public static class SearchProbe {
    public delegate bool ChildCallback(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr window, ChildCallback callback, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder text, int capacity);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr wparam, StringBuilder data);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll", EntryPoint="SendMessageW")] public static extern IntPtr Message(IntPtr window, uint message, IntPtr wparam, IntPtr data);
    [DllImport("user32.dll", EntryPoint="SendMessageW", CharSet=CharSet.Unicode)] public static extern IntPtr PutText(IntPtr window, uint message, IntPtr wparam, string text);
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread, ref ThreadInfo info);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, IntPtr process);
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
    public static string Text(IntPtr window) {
        var text = new StringBuilder(2048);
        SendMessage(window, 0x000D, (IntPtr)text.Capacity, text);
        return text.ToString();
    }
    public static IntPtr Find(IntPtr root, string className, string text) {
        return Find(root, className, text, false);
    }
    public static IntPtr Find(IntPtr root, string className, string text, bool exact) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(root, (window, data) => {
            var name = new StringBuilder(128);
            GetClassName(window, name, name.Capacity);
            if (IsWindowVisible(window) && name.ToString().Equals(className, StringComparison.OrdinalIgnoreCase)) {
                string caption = Text(window);
                if (exact ? caption == text : caption.Contains(text)) { found = window; return false; }
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
'@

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

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("vmd-search-" + [guid]::NewGuid())
New-Item -ItemType Directory $scratch | Out-Null
try {
    Expand-Archive -LiteralPath $Archive -DestinationPath "$scratch/extracted"
    $exe = "$scratch/extracted/VMarkdown-Desktop-windows-x64/VMarkdown-Desktop.exe"
    $folder = (New-Item -ItemType Directory "$scratch/workspace").FullName
    $profile = (New-Item -ItemType Directory "$scratch/profile").FullName
    $dirty = Join-Path $folder 'Draft.md'
    $saved = Join-Path $folder 'Saved 中文.md'
    "# Draft`n`n磁盘匹配" | Set-Content -LiteralPath $dirty -Encoding utf8NoBOM
    "# Saved`n`n磁盘匹配" | Set-Content -LiteralPath $saved -Encoding utf8NoBOM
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
        [Windows.Forms.SendKeys]::SendWait('^+f')
        [void](Wait-Until { [SearchProbe]::Find($root, 'STATIC', 'Search Workspace') } 'Ctrl+Shift+F did not open workspace search.')
        $query = Wait-Until { $h = [SearchProbe]::Focus($root); if ($h -ne [IntPtr]::Zero -and $h -ne $editor) { $h } } 'Search field did not receive focus.'
        [void][SearchProbe]::PutText($query, 0x00C2, [IntPtr]1, '匹配')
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
        [Windows.Forms.SendKeys]::SendWait('^2')
        [Windows.Forms.SendKeys]::SendWait('^+f')
        [void](Wait-Until { [SearchProbe]::Find($root, 'UI2Container', '磁盘匹配') } 'The cross-file match was unavailable in Read.')
        [Windows.Forms.SendKeys]::SendWait('{DOWN}{ENTER}')
        [void](Wait-Until {
            $proc.Refresh()
            if ($proc.MainWindowTitle.StartsWith('Saved 中文.md')) { [SearchProbe]::Find($root, 'STATIC', '磁盘匹配') }
        } 'Read search did not open a new tab with the rendered result.')
        Write-Host 'PASS: Workspace search accepts arrows, Enter and Escape, preserves Source, Edit and Read, and selects the matching text.'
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
