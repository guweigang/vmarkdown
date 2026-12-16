param(
    [Parameter(Mandatory)][string]$Compiler,
    [Parameter(Mandatory)][string]$UiDirectory,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$VerifyRendering,
    [switch]$VerifyDesktopTests,
    [int]$TestShard = 0,
    [int]$TestShardCount = 1,
    [switch]$ScintillaSource,
    [switch]$RichEdit
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/..").Path
$v = (Get-Command $Compiler -CommandType Application).Source
$fallback = Join-Path (Split-Path $v) 'v1_fallback.exe'
if (Test-Path -LiteralPath $fallback) { $v = $fallback }
$ui = (Resolve-Path -LiteralPath $UiDirectory).Path
if (!(Test-Path -LiteralPath (Join-Path $ui 'v.mod'))) { throw "Invalid vlang/ui checkout: $ui" }
$versionMatch = [regex]::Match((Get-Content "$root/v.mod" -Raw), "(?m)^\s*version:\s*'([0-9]+\.[0-9]+\.[0-9]+)'")
if (!$versionMatch.Success) { throw 'Could not read the desktop version from v.mod.' }
$version = $versionMatch.Groups[1].Value
$versionNumbers = $version.Replace('.', ',') + ',0'
$name = 'VMarkdown-Desktop-windows-x64'
$artifactName = if ($ScintillaSource -and $RichEdit) { "$name-native-experiment" }
    elseif ($ScintillaSource) { "$name-scintilla" }
    elseif ($RichEdit) { "$name-richedit-experiment" }
    else { $name }
New-Item -ItemType Directory -Force $OutputDirectory | Out-Null
$output = (Resolve-Path -LiteralPath $OutputDirectory).Path
$scratch = Join-Path ([IO.Path]::GetTempPath()) ("vmarkdown-" + [guid]::NewGuid())
$modules = Join-Path $scratch 'modules'
$module = Join-Path $modules 'ui'
$stage = Join-Path $scratch $name
$binary = Join-Path $stage 'VMarkdown-Desktop.exe'
$archive = Join-Path $output "$artifactName.zip"
New-Item -ItemType Directory $module, $stage -Force | Out-Null
Push-Location $root
try {
    # The pinned compiler expects UI source files at the module root.
    Copy-Item "$ui/*" $module -Recurse -Exclude '.git'
    # Keep HTML comment checks from copying the remaining input at each tag.
    $htmlScanPatch = Join-Path $PSScriptRoot 'ui-html-scan.patch'
    $renderPatch = Join-Path $PSScriptRoot 'ui-win32-render.patch'
    Push-Location $module
    try {
        & git apply --unidiff-zero --check $htmlScanPatch 2>$null
        if ($LASTEXITCODE -eq 0) {
            & git apply --unidiff-zero $htmlScanPatch
            if ($LASTEXITCODE -ne 0) { throw 'Could not apply the HTML parser performance fix.' }
        }
        & git apply --unidiff-zero $renderPatch
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows rendering fixes.' }
        if ($ScintillaSource -or $RichEdit) {
            & git apply (Join-Path $PSScriptRoot 'ui-win32-native-document.patch')
            if ($LASTEXITCODE -ne 0) { throw 'Could not apply the native document hosting hook.' }
        }
        & git apply (Join-Path $PSScriptRoot 'ui-win32-scroll-frame.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows scroll frame update.' }
        Copy-Item "$PSScriptRoot/windows-ui/document_canvas_windows.*" "$module/windows"
        & git apply (Join-Path $PSScriptRoot 'ui-win32-document-canvas.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows document canvas.' }
        & git apply (Join-Path $PSScriptRoot 'ui-win32-textview-editor-range.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows rendered text masking fix.' }
        & git apply (Join-Path $PSScriptRoot 'ui-win32-canvas-editor-bounds.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows canvas editor bounds fix.' }
        & git apply (Join-Path $PSScriptRoot 'ui-win32-clip-backdrop.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows backdrop clipping fix.' }
        & git apply (Join-Path $PSScriptRoot 'ui-win32-editor-chrome.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows editor chrome fix.' }
        & git apply (Join-Path $PSScriptRoot 'ui-win32-editor-backdrop.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows editor backdrop fix.' }
        & git apply (Join-Path $PSScriptRoot 'ui-win32-scrollbar-states.patch')
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Windows scrollbar repaint fix.' }

    } finally {
        Pop-Location
    }
    if ($VerifyRendering) {
        Push-Location $scratch
        try {
            & cl /nologo /O2 /I "$module/windows" "$PSScriptRoot/tests/render-windows.c" `
                /Fe:render-windows.exe /link user32.lib gdi32.lib msimg32.lib
            if ($LASTEXITCODE -ne 0) { throw 'Could not build the Win32 repaint regression.' }
            & ./render-windows.exe
            if ($LASTEXITCODE -ne 0) { throw 'The Win32 repaint regression failed.' }
            Write-Host 'Win32 repaint regression passed.'
        } finally {
            Pop-Location
        }
    }
    foreach ($section in @('core', 'appkit', 'uikit', 'windows', 'linux')) {
        Get-ChildItem "$module/$section" -Filter '*.v' -File | Copy-Item -Destination $module
    }
    Get-Content "$ui/v.mod" | Where-Object { $_ -notmatch '^\s*subdirs:' } |
        Set-Content "$module/v.mod" -Encoding utf8NoBOM

    $sdkFlags = '/FI"' + "$root/desktop/msvc_sdk_compat.h" + '"'
    $nativeFlags = @()
    if ($ScintillaSource -or $RichEdit) {
        $nativeFlags += @('-d', 'desktop_native_document')
    }
    if ($RichEdit) {
        $nativeFlags += @('-d', 'desktop_richedit')
        $sdkFlags += ' /DVMD_RICHEDIT'
    }
    if ($ScintillaSource) {
        $archives = @(
            @{ File = 'scite570.zip'; SHA256 = 'ada5f87a6721b51f162709b339a8d15e11a566e14a6ee80ab7eafbba5a0dbd88' },
            @{ File = 'wscite570.zip'; SHA256 = '2a3913b267d1b243715751fa25231bf0dc0cee023823d12311358e08349133f9' }
        )
        foreach ($dependency in $archives) {
            $download = Join-Path $scratch $dependency.File
            & curl.exe --fail --silent --show-error --location --retry 1 --retry-all-errors --connect-timeout 15 --max-time 60 "https://www.scintilla.org/$($dependency.File)" --output $download
            if ($LASTEXITCODE -ne 0) {
                & curl.exe --fail --silent --show-error --location --retry 2 --retry-all-errors --connect-timeout 15 --max-time 60 "https://downloads.sourceforge.net/project/scintilla/SciTE/5.7.0/$($dependency.File)" --output $download
                if ($LASTEXITCODE -ne 0) { throw "Could not download the pinned Scintilla archive $($dependency.File)." }
            }
            if ((Get-FileHash -LiteralPath $download).Hash -ne $dependency.SHA256) {
                throw "Scintilla checksum mismatch for $($dependency.File)."
            }
            Expand-Archive -LiteralPath $download -DestinationPath $scratch
        }
        $sdkFlags += ' /I"' + "$scratch/scintilla/include" + '"'
        $nativeFlags += @('-d', 'desktop_scintilla_source')
        $sdkFlags += ' /DVMD_SCINTILLA_SOURCE'
        Copy-Item "$scratch/wscite/Scintilla.dll" -Destination $stage
        New-Item -ItemType Directory "$stage/licenses/scintilla" -Force | Out-Null
        Copy-Item "$scratch/scintilla/License.txt" -Destination "$stage/licenses/scintilla/"
    }

    if ($VerifyDesktopTests) {
        if ($TestShardCount -lt 1 -or $TestShard -lt 0 -or $TestShard -ge $TestShardCount) {
            throw 'Invalid Windows desktop test shard.'
        }
        $testTargets = @('desktop')
        if ($TestShardCount -gt 1) {
            $files = @(Get-ChildItem "$root/desktop" -Recurse -File |
                Where-Object { $_.Name -match '_test(?:[.][a-zA-Z0-9_]+)?[.]v$' } |
                Sort-Object -Property FullName)
            $testTargets = @(for ($i = $TestShard; $i -lt $files.Count; $i += $TestShardCount) {
                $files[$i].FullName
            })
            if ($testTargets.Count -eq 0) { throw 'Windows desktop test shard has no files.' }
            Write-Host "Windows desktop test shard $($TestShard + 1)/$TestShardCount ($($testTargets.Count) files)"
        }
        & $v -cc msvc -cflags $sdkFlags -path "$modules|@vlib|@vmodules" test @testTargets
        if ($LASTEXITCODE -ne 0) { throw 'The Windows desktop unit suite failed.' }
        return
    }

    Copy-Item assets/VMD.ico "$scratch/VMD.ico"
    @"
1 ICON "VMD.ico"
1 VERSIONINFO
FILEVERSION $versionNumbers
PRODUCTVERSION $versionNumbers
FILEOS 0x40004L
FILETYPE 0x1L
BEGIN
    BLOCK "StringFileInfo"
    BEGIN
        BLOCK "040904B0"
        BEGIN
            VALUE "FileDescription", "VMarkdown Desktop"
            VALUE "FileVersion", "$version"
            VALUE "InternalName", "VMarkdown-Desktop"
            VALUE "OriginalFilename", "VMarkdown-Desktop.exe"
            VALUE "ProductName", "VMarkdown"
            VALUE "ProductVersion", "$version"
        END
    END
    BLOCK "VarFileInfo"
    BEGIN
        VALUE "Translation", 0x409, 1200
    END
END
"@ | Set-Content "$scratch/vmarkdown.rc" -Encoding ascii
    Push-Location $scratch
    try {
        & rc /nologo /fo vmarkdown.res vmarkdown.rc
        if ($LASTEXITCODE -ne 0) { throw 'Could not compile the Windows icon and version metadata.' }
    } finally {
        Pop-Location
    }

    $resource = '"' + "$scratch/vmarkdown.res" + '"'
    & $v -prod -cc msvc -cflags $sdkFlags -ldflags $resource -subsystem console `
        @nativeFlags -path "$modules|@vlib|@vmodules" -o $binary desktop
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $binary)) { throw 'Desktop compilation failed.' }
    # Keep V's wide CRT entry point and launch without a console window.
    & editbin /SUBSYSTEM:WINDOWS $binary
    if ($LASTEXITCODE -ne 0) { throw 'Could not set the Windows GUI subsystem.' }
    $headers = & dumpbin /HEADERS $binary | Out-String
    if ($LASTEXITCODE -ne 0 -or $headers -notmatch '8664 machine' -or $headers -notmatch '\(Windows GUI\)') {
        throw 'Expected an x64 Windows GUI executable.'
    }
    if ((Get-Item -LiteralPath $binary).VersionInfo.ProductVersion -ne $version) {
        throw 'Executable version differs from v.mod.'
    }

    $crt = Get-ChildItem (Join-Path $env:VCINSTALLDIR 'Redist/MSVC') -Directory |
        Where-Object { $_.Name -match '^\d+(\.\d+){1,3}$' } |
        Sort-Object { [version]$_.Name } -Descending |
        ForEach-Object { Join-Path $_.FullName 'x64/Microsoft.VC143.CRT' } |
        Where-Object { Test-Path -LiteralPath (Join-Path $_ 'vcruntime140.dll') } |
        Select-Object -First 1
    if (!$crt) { throw 'Could not find the Visual C++ x64 redistributable files.' }
    Get-ChildItem -LiteralPath $crt -Filter '*.dll' -File | Copy-Item -Destination $stage
    New-Item -ItemType Directory "$stage/fonts" | Out-Null
    foreach ($asset in @('MaterialIcons-Regular.ttf', 'MaterialIcons-LICENSE.txt')) {
        Copy-Item -LiteralPath "$ui/assets/fonts/$asset" -Destination "$stage/fonts"
    }
    $rgLock = Get-Content desktop/ripgrep.lock
    $rgVersion = $rgLock[0]
    $rgTarget = 'x86_64-pc-windows-msvc'
    $rgPin = $rgLock | Where-Object { $_.StartsWith("$rgTarget ") } | Select-Object -First 1
    if (!$rgPin) { throw 'Missing ripgrep Windows x64 pin.' }
    $rgName = "ripgrep-$rgVersion-$rgTarget"
    $rgArchive = $env:VMD_RIPGREP_ARCHIVE
    if (!$rgArchive) {
        $rgArchive = "$scratch/$rgName.zip"
        Invoke-WebRequest -Uri "https://github.com/BurntSushi/ripgrep/releases/download/$rgVersion/$rgName.zip" -OutFile $rgArchive
    }
    if ((Get-FileHash -LiteralPath $rgArchive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $rgPin.Split(' ')[1]) {
        throw 'ripgrep archive checksum mismatch.'
    }
    Expand-Archive -LiteralPath $rgArchive -DestinationPath "$scratch/rg"
    Copy-Item -LiteralPath "$scratch/rg/$rgName/rg.exe" -Destination $stage
    New-Item -ItemType Directory "$stage/licenses/ripgrep" -Force | Out-Null
    foreach ($license in @('COPYING', 'LICENSE-MIT', 'UNLICENSE')) {
        Copy-Item -LiteralPath "$scratch/rg/$rgName/$license" -Destination "$stage/licenses/ripgrep"
    }
    $mermaidArchive = $env:VMD_MERMAID_ARCHIVE
    if (!$mermaidArchive) {
        $mermaidArchive = "$scratch/mermaid-12.4.1.tgz"
        Invoke-WebRequest -Uri 'https://registry.npmjs.org/mermaid/-/mermaid-12.4.1.tgz' -OutFile $mermaidArchive
    }
    if ((Get-FileHash -LiteralPath $mermaidArchive -Algorithm SHA256).Hash.ToLowerInvariant() -ne
        '451500a73f3f24f6c973ba489dd12cdefa393511d14c3425037b5ba022a34dd6') {
        throw 'Mermaid archive checksum mismatch.'
    }
    New-Item -ItemType Directory "$scratch/mermaid", "$stage/mermaid" | Out-Null
    & tar -xzf $mermaidArchive -C "$scratch/mermaid" package/dist/mermaid.min.js package/LICENSE
    if ($LASTEXITCODE -ne 0) { throw 'Could not extract Mermaid assets.' }
    Copy-Item "$scratch/mermaid/package/dist/mermaid.min.js", "$scratch/mermaid/package/LICENSE",
        desktop/mermaid/index.html, desktop/mermaid/render.js -Destination "$stage/mermaid"
    Copy-Item LICENSE, THIRD_PARTY_NOTICES.md, CHANGELOG.md, assets/vmarkdown_logo.png -Destination $stage
    @"
VMarkdown Desktop $version for Windows x64

Extract the complete archive, then open VMarkdown-Desktop.exe.
You can also pass a Markdown file path to the executable.
Mermaid diagrams use the installed Microsoft Edge browser for background rendering.
"@ | Set-Content "$stage/README-Windows.txt" -Encoding utf8

    if ($ScintillaSource) {
        Add-Content "$stage/README-Windows.txt" 'This build uses Scintilla in Source mode.'
    }
    if ($RichEdit) {
        Add-Content "$stage/README-Windows.txt" 'This build includes the RichEdit Read/Edit experiment. Unsupported documents open in the established view.'
    }
    Compress-Archive -Path $stage -DestinationPath $archive -Force
    Expand-Archive -LiteralPath $archive -DestinationPath "$scratch/extracted"
    $unpacked = Join-Path "$scratch/extracted" $name
    $packagedExe = Join-Path $unpacked 'VMarkdown-Desktop.exe'
    & "$unpacked/rg.exe" --version
    if ($LASTEXITCODE -ne 0) { throw 'Packaged ripgrep could not start.' }
    $fixture = Join-Path $scratch 'Windows smoke 測試.md'
    '# Windows smoke' | Set-Content -LiteralPath $fixture -Encoding utf8NoBOM
    $smokeProfile = New-Item -ItemType Directory -Path "$scratch/profile"
    $process = Start-Process -FilePath $packagedExe -WorkingDirectory $unpacked `
        -ArgumentList ('"' + $fixture + '"') -Environment @{ APPDATA = $smokeProfile.FullName } -PassThru
    try {
        $deadline = [DateTime]::UtcNow.AddSeconds(30)
        $caption = [IO.Path]::GetFileName($fixture)
        do {
            Start-Sleep -Milliseconds 200
            $process.Refresh()
            if ($process.HasExited) { throw "Packaged app quit early with exit code $($process.ExitCode)." }
            $opened = $process.MainWindowTitle.StartsWith($caption)
        } while (!$opened -and [DateTime]::UtcNow -lt $deadline)
        if (!$opened) { throw "Packaged app did not open the fixture. Window title: '$($process.MainWindowTitle)'." }
        Write-Host "PASS: Packaged Windows app opened '$caption'."
    } finally {
        if (!$process.HasExited) {
            if (!$process.CloseMainWindow() -or !$process.WaitForExit(5000)) {
                Stop-Process -InputObject $process -Force
                $process.WaitForExit()
            }
        }
        $process.Dispose()
    }
    $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText("$archive.sha256", "$hash  $artifactName.zip`n", [Text.Encoding]::ASCII)
    Write-Host "Packaged $archive"
} finally {
    Pop-Location
    Remove-Item -LiteralPath $scratch -Recurse -Force
}
