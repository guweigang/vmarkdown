param([Parameter(Mandatory)][string]$Archive, [Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $OutputDirectory | Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class PinyinProbe {
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct Gui {
        public uint Size, Flags;
        public IntPtr Active, Focus, Capture, Menu, Move, Caret;
        public Rect CaretRect;
    }
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, IntPtr process);
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint id, ref Gui info);
    [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder text, int count);
    [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
    public static int Language(IntPtr window) {
        return (int)(GetKeyboardLayout(GetWindowThreadProcessId(window, IntPtr.Zero)).ToInt64() & 0xffff);
    }
    public static string FocusClass(IntPtr window) {
        var info = new Gui { Size = (uint)Marshal.SizeOf<Gui>() };
        if (!GetGUIThreadInfo(GetWindowThreadProcessId(window, IntPtr.Zero), ref info)) return "";
        var kind = new StringBuilder(128);
        GetClassName(info.Focus, kind, kind.Capacity);
        return kind.ToString();
    }
}
'@
function Wait-Until([scriptblock]$Condition, [string]$Failure) {
    $deadline = [DateTime]::UtcNow.AddSeconds(10)
    do {
        $value = & $Condition
        if ($value -is [IntPtr]) {
            if ($value -ne [IntPtr]::Zero) { return $value }
        } elseif ($value) { return $value }
        Start-Sleep -Milliseconds 125
    } while ([DateTime]::UtcNow -lt $deadline)
    throw $Failure
}
function Key([byte]$VirtualKey, [byte]$Modifier = 0, [switch]$Extended) {
    $modifierFlags = [uint32]($Modifier -eq 0x5b)
    if ($Modifier) { [PinyinProbe]::keybd_event($Modifier, 0, $modifierFlags, [UIntPtr]::Zero) }
    $flags = [uint32]$Extended.IsPresent
    [PinyinProbe]::keybd_event($VirtualKey, 0, $flags, [UIntPtr]::Zero)
    [PinyinProbe]::keybd_event($VirtualKey, 0, ($flags -bor 2), [UIntPtr]::Zero)
    if ($Modifier) { [PinyinProbe]::keybd_event($Modifier, 0, ($modifierFlags -bor 2), [UIntPtr]::Zero) }
    Start-Sleep -Milliseconds 130
}
function Capture([string]$Name) {
    $image = New-Object Drawing.Bitmap 1024, 720
    $graphics = [Drawing.Graphics]::FromImage($image)
    try {
        $graphics.CopyFromScreen(0, 0, 0, 0, $image.Size)
        $image.Save((Join-Path $OutputDirectory "$Name.png"), [Drawing.Imaging.ImageFormat]::Png)
    } finally { $graphics.Dispose(); $image.Dispose() }
}

$archiveDir = Join-Path $env:RUNNER_TEMP 'vmd-ime-package'
Expand-Archive -LiteralPath $Archive -DestinationPath $archiveDir -Force
$binary = Join-Path $archiveDir 'VMarkdown-Desktop-windows-x64/VMarkdown-Desktop.exe'
$failures = @()
foreach ($mode in @('source', 'edit')) {
    $profile = New-Item -ItemType Directory -Force (Join-Path $env:RUNNER_TEMP "vmd-ime-$mode")
    $path = Join-Path $profile.FullName 'composition.md'
    $ready = Join-Path $profile.FullName 'ready'
    [IO.File]::WriteAllText($path, 'LEFT RIGHT', [Text.UTF8Encoding]::new($false))
    $process = Start-Process $binary -ArgumentList ('"' + $path + '"') -PassThru -Environment @{ APPDATA = $profile.FullName; VMD_NATIVE_DOCUMENT_READY = $ready }
    try {
        $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'VMarkdown did not open'
        [void](Wait-Until { (Test-Path $ready) -and (Get-Content $ready -Raw) -match '^preview:' } 'Read did not mount')
        [void][PinyinProbe]::SetForegroundWindow($root)
        if ($mode -eq 'source') { Key 0x33 0x11; $class = 'Scintilla' } else { Key 0x31 0x11; $class = 'RichEdit50W' }
        [void](Wait-Until { (Test-Path $ready) -and (Get-Content $ready -Raw) -match "^${mode}:" } "$mode did not mount")
        [void](Wait-Until { [PinyinProbe]::FocusClass($root) -eq $class } "$mode did not focus the actual native control")
        Key 0x24 -Extended
        foreach ($i in 1..5) { Key 0x27 -Extended }
        for ($i = 0; $i -lt 3 -and [PinyinProbe]::Language($root) -ne 0x0804; $i++) { Key 0x20 0x5b }
        $language = [PinyinProbe]::Language($root)
        if ($language -ne 0x0804) { throw ('Microsoft Pinyin did not activate in the {0} editor. HKL language=0x{1:X4}' -f $mode,$language) }
        Write-Host "Microsoft Pinyin input language is active in $mode."
        foreach ($letter in 'NIHAO'.ToCharArray()) { Key ([byte]$letter) }
        Start-Sleep -Milliseconds 350
        Capture "$mode-composition"
        Key 0x20
        Start-Sleep -Milliseconds 250
        Capture "$mode-committed"
        for ($i = 0; $i -lt 3 -and [PinyinProbe]::Language($root) -ne 0x0409; $i++) { Key 0x20 0x5b }
        if ([PinyinProbe]::Language($root) -ne 0x0409) { throw 'Could not switch back to the English keyboard after candidate confirmation.' }
        Key 0x58
        Key 0x53 0x11
        try {
            [void](Wait-Until { [IO.File]::ReadAllText($path) -ceq 'LEFT 你好xRIGHT' } 'Expected committed 你好 followed by the caret marker.')
        } catch {
            throw "$_ Saved text: $([IO.File]::ReadAllText($path))"
        }
        Write-Host "PASS: Microsoft Pinyin typed nihao in $mode, committed 你好 with Space, and inserted x immediately after the commit."
    } catch {
        $failures += "${mode}: $_"
        Write-Warning $failures[-1]
    } finally {
        if (!$process.HasExited) { Stop-Process -Id $process.Id -Force; [void]$process.WaitForExit(5000) }
    }
}
if ($failures.Count -gt 0) { throw ($failures -join [Environment]::NewLine) }
