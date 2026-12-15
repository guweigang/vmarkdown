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
    [DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr window, uint message, IntPtr wparam, IntPtr lparam);
    [DllImport("user32.dll", EntryPoint="SendMessageW", CharSet=CharSet.Unicode)]
    static extern IntPtr ReadMessage(IntPtr window, uint message, IntPtr length, StringBuilder buffer);
    public static string Text(IntPtr window) {
        var result = new StringBuilder(4096);
        ReadMessage(window, 0x0D, (IntPtr)result.Capacity, result);
        return result.ToString();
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
        if ($value) { return $value }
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
    $launch = '--native-document "' + $fixture + '"'
    $process = Start-Process -FilePath $binary -ArgumentList $launch -PassThru -Environment @{ APPDATA = $profile.FullName }
    $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'The native document app did not open'
    $keyboard = New-Object -ComObject WScript.Shell

    function Press-Key([string]$Keys) {
        [void]$keyboard.AppActivate($process.Id)
        $keyboard.SendKeys($Keys)
        Start-Sleep -Milliseconds 180
    }

    function Find-Editor([string]$Type) {
        Wait-Until { [NativeDocumentProbe]::VisibleEditor($root, $Type) } "The visible $Type control did not mount"
    }

    function Type-Character($Control, [char]$Character) {
        [void][NativeDocumentProbe]::SendMessageW($Control, 0x102, [IntPtr][int]$Character, [IntPtr]1)
        Start-Sleep -Milliseconds 200
    }

    function Check-Saved([string]$Expected, [string]$Message) {
        Press-Key '^s'
        [void](Wait-Until { [IO.File]::ReadAllText($fixture) -ceq $Expected } $Message)
    }

    $rich = Find-Editor 'RichEdit50W'
    $readText = Wait-Until {
        $candidate = [NativeDocumentProbe]::Text($rich)
        if ($candidate.Contains('cell')) { $candidate }
    } 'Read mode did not load the document into RichEdit'
    Type-Character $rich 'X'
    if ([NativeDocumentProbe]::Text($rich) -cne $readText) { throw 'Read mode accepted typing' }
    Write-Host 'PASS: RichEdit Read shows the document and rejects typing.'
    Press-Key '^3'
    $source = Find-Editor 'Scintilla'
    $byteOffset = [Text.Encoding]::UTF8.GetByteCount($original.Substring(0, $original.IndexOf('cell') + 4))
    [void][NativeDocumentProbe]::SendMessageW($source, 2160, [IntPtr]$byteOffset, [IntPtr]$byteOffset)
    Type-Character $source 'S'
    $afterSource = $original.Replace('cell', 'cellS')
    Check-Saved $afterSource 'Scintilla character, UTF-8 or CRLF did not save correctly'

    Press-Key '^1'
    $rich = Find-Editor 'RichEdit50W'
    Type-Character $rich 'E'
    Check-Saved ($afterSource.Replace('cellS', 'cellSE')) 'RichEdit did not edit the same Markdown cell after switching mode'

    Press-Key '^z'
    Check-Saved $afterSource 'Undo did not revert the rendered edit'
    Press-Key '^3'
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
    $process = Start-Process -FilePath $binary -ArgumentList $launch -PassThru -Environment @{ APPDATA = $profile.FullName }
    $root = Wait-Until { $process.Refresh(); $process.MainWindowHandle } 'The saved Markdown did not reopen'
    $reopened = Find-Editor 'RichEdit50W'
    if (![NativeDocumentProbe]::Text($reopened).Contains('cellS')) {
        throw 'The reopened RichEdit view lost the saved cell value'
    }
    Write-Host 'PASS: packaged Scintilla Source and shared RichEdit Read/Edit, Unicode table caret, CRLF save, cross-mode undo/redo, close and reopen.'
} finally {
    if ($process -and !$process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction Continue
        [void]$process.WaitForExit(5000)
    }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction Continue
}
