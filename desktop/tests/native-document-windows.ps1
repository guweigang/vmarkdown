param(
    [Parameter(Mandatory)][string]$Archive,
    [switch]$ScintillaSourceOnly
)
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
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeoutW(IntPtr window, uint message,
        IntPtr wparam, IntPtr lparam, uint flags, uint timeout, out IntPtr result);
    public static int ScintillaValue(IntPtr editor, uint message, int argument) {
        if (SendMessageTimeoutW(editor, message, new IntPtr(argument), IntPtr.Zero, 2, 1000, out var result) == IntPtr.Zero) {
            throw new Exception("Scintilla did not answer the message " + message);
        }
        return result.ToInt32();
    }
    public static int ScintillaPosition(IntPtr editor, uint message) {
        return ScintillaValue(editor, message, 0);
    }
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
    public static IntPtr FindEditor(IntPtr root, string type, bool visible) {
        IntPtr result = IntPtr.Zero;
        EnumChildWindows(root, (window, _) => {
            var name = new StringBuilder(128);
            GetClassName(window, name, name.Capacity);
            if ((!visible || IsWindowVisible(window)) && name.ToString().Equals(type, StringComparison.OrdinalIgnoreCase)) {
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
    if ($ScintillaSourceOnly) {
        $original = $original.Replace('| Left', 'Plain **strong text** and *emphasis text*, with `snippet`.' + "`r`n`r`n| Left")
    }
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
        $editor = Wait-Until { [NativeDocumentProbe]::FindEditor($root, $Type, $true) } "The visible $Type control did not mount"
        if ([NativeDocumentProbe]::VisibleEditorCount($root) -ne 1) {
            throw 'More than one native document control is visible'
        }
        return $editor
    }

    function Check-Saved([string]$Expected, [string]$Message) {
        Press-Key '^s'
        [void](Wait-Until { [IO.File]::ReadAllText($fixture) -ceq $Expected } $Message)
    }

    function Assert-StandardView {
        [void](Wait-Until { [NativeDocumentProbe]::VisibleEditorCount($root) -eq 0 } 'An experimental editor stayed visible outside Source')
        if ([NativeDocumentProbe]::FindEditor($root, 'RichEdit50W', $false) -ne [IntPtr]::Zero) {
            throw 'The Scintilla-only package created a RichEdit window'
        }
    }

    if ($ScintillaSourceOnly) {
        Assert-StandardView
    } else {
        Wait-Mode 'preview'
        $rich = Find-Editor 'RichEdit50W'
        if (([NativeDocumentProbe]::GetWindowLongPtrW($rich, -16).ToInt64() -band 0x800) -eq 0) {
            throw 'The loaded Read mode RichEdit is not read-only'
        }
        Write-Host 'PASS: RichEdit Read loaded the document in read-only mode.'
    }
    Press-Key '^3'
    Wait-Mode 'source'
    $source = Find-Editor 'Scintilla'
    function Get-SourceStyle([string]$Needle) {
        $position = $original.IndexOf($Needle, [StringComparison]::Ordinal)
        if ($position -lt 0) { throw "Missing source-style fixture text: $Needle" }
        $offset = [Text.Encoding]::UTF8.GetByteCount($original.Substring(0, $position))
        return [NativeDocumentProbe]::ScintillaValue($source, 2010, $offset) # SCI_GETSTYLEAT
    }

    if ($ScintillaSourceOnly) {
        $headingStyle = Get-SourceStyle 'heading'
        $plainStyle = Get-SourceStyle 'Plain'
        $codeStyle = Get-SourceStyle 'snippet'
        $headingColor = [NativeDocumentProbe]::ScintillaValue($source, 2481, $headingStyle) # SCI_STYLEGETFORE
        $plainColor = [NativeDocumentProbe]::ScintillaValue($source, 2481, $plainStyle)
        $codeColor = [NativeDocumentProbe]::ScintillaValue($source, 2481, $codeStyle)
        if ($headingColor -eq $plainColor -or $codeColor -eq $plainColor) {
            throw 'Markdown headings and inline code did not receive distinct Source colors'
        }
        if ([NativeDocumentProbe]::ScintillaValue($source, 2483, (Get-SourceStyle 'strong text')) -ne 1 -or
            [NativeDocumentProbe]::ScintillaValue($source, 2484, (Get-SourceStyle 'emphasis text')) -ne 1) {
            throw 'Markdown strong text and emphasis did not receive bold and italic Source styles'
        }
        Write-Host 'PASS: Scintilla applies Markdown colors and font traits at UTF-8 byte offsets.'
    }
    Send-Key 0x23 -Control -Extended
    Send-Key 0x26 -Extended
    Send-Key 0x23 -Extended
    Send-Key 0x25 -Extended
    Send-Key 0x25 -Extended
    Send-Key 0x53
    $afterSource = $original.Replace('cell', 'cells')
    Check-Saved $afterSource 'Scintilla character, UTF-8 or CRLF did not save correctly'

    Press-Key '^1'
    if ($ScintillaSourceOnly) {
        Assert-StandardView
        Press-Key '^2'
        Assert-StandardView
    } else {
        Wait-Mode 'edit'
        $rich = Find-Editor 'RichEdit50W'
        Send-Key 0x45
        Check-Saved ($afterSource.Replace('cells', 'cellse')) 'RichEdit did not edit the same Markdown cell after switching mode'

        Press-Key '^z'
        Check-Saved $afterSource 'Undo did not revert the rendered edit'
    }
    Press-Key '^3'
    Wait-Mode 'source'
    $source = Find-Editor 'Scintilla'
    Press-Key '^z'
    Check-Saved $original 'Undo did not cross the mode switch and revert the Source edit'
    Press-Key '^y'
    Check-Saved $afterSource 'Redo did not restore the Source edit'
    Press-Key '^w'
    [void](Wait-Until { [NativeDocumentProbe]::FindEditor($root, 'Scintilla', $true) -eq [IntPtr]::Zero } 'Closing the document left the source surface visible')
    if (!$process.HasExited) {
        Stop-Process -Id $process.Id -Force
        [void]$process.WaitForExit(5000)
    }
    Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
    $process = Start-Process -FilePath $binary -ArgumentList $launch -PassThru -Environment $probeEnvironment
    $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'The saved Markdown did not reopen'
    if ($ScintillaSourceOnly) {
        Assert-StandardView
        Press-Key '^3'
        Wait-Mode 'source'
        $null = Find-Editor 'Scintilla'
    } else {
        Wait-Mode 'preview'
        $null = Find-Editor 'RichEdit50W'
    }
    if ([IO.File]::ReadAllText($fixture) -cne $afterSource) { throw 'The reopened Markdown lost the saved cell value' }
    Write-Host 'PASS: packaged Scintilla, Unicode table caret, CRLF save, cross-mode undo/redo, close and reopen.'

    if ($ScintillaSourceOnly) {
        Stop-Process -Id $process.Id -Force
        [void]$process.WaitForExit(5000)

        # A large CRLF document exercises the native view without relying on renderer timings.
        $fixture = Join-Path $scratch 'large-中文.md'
        $large = "# Unicode 中文🙂`r`n`r`n" + ('Line of Markdown with 中文 and UTF-8 emoji 🙂.' + "`r`n") * 6500
        [IO.File]::WriteAllText($fixture, $large, [Text.UTF8Encoding]::new($false))
        $launch = '"' + $fixture + '"'
        Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
        $process = Start-Process -FilePath $binary -ArgumentList $launch -PassThru -Environment $probeEnvironment
        $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'The large Markdown did not open'
        Press-Key '^3'
        Wait-Mode 'source'
        $source = Find-Editor 'Scintilla'
        Send-Key 0x23 -Control -Extended
        [void](Wait-Until {
            [NativeDocumentProbe]::ScintillaPosition($source, 2008) -eq [Text.Encoding]::UTF8.GetByteCount($large)
        } 'Ctrl+End did not reach the last byte of the large source file')
        [void](Wait-Until {
            [NativeDocumentProbe]::ScintillaPosition($source, 2152) -gt 6000
        } 'Scintilla did not scroll near the end of the file')
        Set-Clipboard -Value '候选词'
        Press-Key '^v'
        Send-Key 0x0d
        Check-Saved ($large + "候选词`r`n") 'Large Scintilla document did not preserve the pasted Unicode or CRLF'
        Write-Host 'PASS: large Scintilla document scroll, byte caret, Unicode paste and save.'

        # Check startup and Source editing when the optional DLL is unavailable.
        Stop-Process -Id $process.Id -Force
        [void]$process.WaitForExit(5000)
        Rename-Item -LiteralPath (Join-Path (Split-Path $binary) 'Scintilla.dll') -NewName 'Scintilla.disabled'
        $fixture = Join-Path $scratch 'fallback.md'
        [IO.File]::WriteAllText($fixture, "# Fallback`n", [Text.UTF8Encoding]::new($false))
        $process = Start-Process -FilePath $binary -ArgumentList ('"' + $fixture + '"') -PassThru -Environment $probeEnvironment
        $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'VMarkdown did not start with the Scintilla DLL disabled'
        Press-Key '^3'
        Assert-StandardView
        Send-Key 0x23 -Control -Extended
        Send-Key 0x58
        Check-Saved "# Fallback`nx" 'The standard Source editor did not save with Scintilla.dll unavailable'
        Write-Host 'PASS: Source falls back to the built-in editor without Scintilla.dll.'
    }
} finally {
    if ($process -and !$process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction Continue
        [void]$process.WaitForExit(5000)
    }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction Continue
}
