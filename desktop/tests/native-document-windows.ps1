param([Parameter(Mandatory)][string]$Archive)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class NativeDocumentProbe {
    public delegate bool Visitor(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr window, Visitor visitor, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int length);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern IntPtr GetWindowLongPtrW(IntPtr window, int index);
    public static int VisibleEditorCount(IntPtr root) {
        int count = 0;
        EnumChildWindows(root, (window, _) => {
            var name = new StringBuilder(128);
            GetClassName(window, name, name.Capacity);
            string kind = name.ToString();
            if (IsWindowVisible(window) && (kind.Equals("Scintilla", StringComparison.OrdinalIgnoreCase)
                || kind.Equals("RichEdit50W", StringComparison.OrdinalIgnoreCase))) count++;
            return true;
        }, IntPtr.Zero);
        return count;
    }
    public static IntPtr VisibleEditor(IntPtr root, string type) {
        IntPtr result = IntPtr.Zero;
        EnumChildWindows(root, (window, _) => {
            var name = new StringBuilder(128);
            GetClassName(window, name, name.Capacity);
            if (IsWindowVisible(window) && name.ToString().Equals(type, StringComparison.OrdinalIgnoreCase)) {
                result = window;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return result;
    }
}
'@

function Wait-Until([scriptblock]$Condition, [string]$Failure) {
    $end = [DateTime]::UtcNow.AddSeconds(12)
    do {
        $value = & $Condition
        if ($value -is [IntPtr]) {
            if ($value -ne [IntPtr]::Zero) { return $value }
        } elseif ($value) {
            return $value
        }
        Start-Sleep -Milliseconds 75
    } while ([DateTime]::UtcNow -lt $end)
    throw $Failure
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("vmd-native-document-" + [Guid]::NewGuid())
New-Item -Path $scratch -ItemType Directory | Out-Null
$process = $null
try {
    Expand-Archive -LiteralPath $Archive -DestinationPath $scratch
    $binary = Join-Path $scratch 'VMarkdown-Desktop-windows-x64/VMarkdown-Desktop.exe'
    $fixture = Join-Path $scratch 'native-中文.md'
    $original = "# 中文🙂 heading`r`n`r`n| Left | Right |`r`n| --- | --- |`r`n| one | cell |`r`n"
    [IO.File]::WriteAllText($fixture, $original, [Text.UTF8Encoding]::new($false))
    $profile = New-Item -ItemType Directory (Join-Path $scratch 'profile')
    $launch = '"' + $fixture + '"'
    $ready = Join-Path $scratch 'native-ready.txt'
    $probeEnvironment = @{ APPDATA = $profile.FullName; VMD_NATIVE_DOCUMENT_READY = $ready }
    $process = Start-Process -FilePath $binary -ArgumentList $launch -PassThru -Environment $probeEnvironment
    $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'The native document app did not open'
    function Send-Key([byte]$Key, [switch]$Control, [switch]$Extended) {
        [void][NativeDocumentProbe]::SetForegroundWindow($root)
        if ($Control) { [NativeDocumentProbe]::keybd_event(0x11,0,0,[UIntPtr]::Zero) }
        $flags = [uint32]$Extended.IsPresent
        [NativeDocumentProbe]::keybd_event($Key,0,$flags,[UIntPtr]::Zero)
        [NativeDocumentProbe]::keybd_event($Key,0,($flags -bor 2),[UIntPtr]::Zero)
        if ($Control) { [NativeDocumentProbe]::keybd_event(0x11,0,2,[UIntPtr]::Zero) }
        Start-Sleep -Milliseconds 180
    }

    function Press-Key([string]$Keys) {
        Send-Key ([byte][char]$Keys.Substring(1).ToUpperInvariant()) -Control
    }

    function Wait-Mode([string]$Mode) {
        [void](Wait-Until {
            (Test-Path $ready) -and (Get-Content -LiteralPath $ready -Raw -ErrorAction SilentlyContinue) -match "^${Mode}:[1-9][0-9]*$"
        } "The native $Mode view did not report a loaded document")
    }

    function Find-Editor([string]$Type) {
        $editor = Wait-Until { [NativeDocumentProbe]::VisibleEditor($root, $Type) } "The visible $Type control did not mount"
        if ([NativeDocumentProbe]::VisibleEditorCount($root) -ne 1) {
            throw 'More than one native document control is visible'
        }
        return $editor
    }

    function Check-Saved([string]$Expected, [string]$Message) {
        Press-Key '^s'
        [void](Wait-Until { [IO.File]::ReadAllText($fixture) -ceq $Expected } $Message)
    }

    Wait-Mode 'edit'
    $rich = Find-Editor 'RichEdit50W'
    Press-Key '^2'
    [void](Wait-Until {
        ([NativeDocumentProbe]::GetWindowLongPtrW($rich, -16).ToInt64() -band 0x800) -ne 0
    } 'The opened RichEdit did not switch to read-only')
    Write-Host 'PASS: The shared RichEdit switched to read-only.'
    Press-Key '^2'
    Press-Key '^3'
    Wait-Mode 'source'
    $source = Find-Editor 'Scintilla'
    Send-Key 0x23 -Control -Extended
    Send-Key 0x26 -Extended
    Send-Key 0x23 -Extended
    Send-Key 0x25 -Extended
    Send-Key 0x25 -Extended
    Send-Key 0x53
    $afterSource = $original.Replace('cell', 'cells')
    Check-Saved $afterSource 'Scintilla character, UTF-8 or CRLF did not save correctly'

    Press-Key '^1'
    Wait-Mode 'edit'
    $rich = Find-Editor 'RichEdit50W'
    Send-Key 0x45
    Check-Saved ($afterSource.Replace('cells', 'cellse')) 'RichEdit did not edit the same Markdown cell after switching mode'

    Press-Key '^z'
    Check-Saved $afterSource 'Undo did not revert the rendered edit'
    Press-Key '^3'
    Wait-Mode 'source'
    $source = Find-Editor 'Scintilla'
    Press-Key '^z'
    Check-Saved $original 'Undo did not cross the mode switch and revert the Source edit'
    Press-Key '^y'
    Check-Saved $afterSource 'Redo did not restore the Source edit'
    Press-Key '^w'
    [void](Wait-Until { [NativeDocumentProbe]::VisibleEditor($root, 'Scintilla') -eq [IntPtr]::Zero } 'Closing the document left the source surface visible')
    if (!$process.HasExited) {
        Stop-Process -Id $process.Id -Force
        [void]$process.WaitForExit(5000)
    }
    Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
    $process = Start-Process -FilePath $binary -ArgumentList $launch -PassThru -Environment $probeEnvironment
    $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'The saved Markdown did not reopen'
    Wait-Mode 'edit'
    $null = Find-Editor 'RichEdit50W'
    if ([IO.File]::ReadAllText($fixture) -cne $afterSource) { throw 'The reopened Markdown lost the saved cell value' }
    Write-Host 'PASS: packaged Scintilla Source and shared RichEdit, Unicode table caret, CRLF save, cross-mode undo/redo, close and reopen.'
} finally {
    if ($process -and !$process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction Continue
        [void]$process.WaitForExit(5000)
    }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction Continue
}
