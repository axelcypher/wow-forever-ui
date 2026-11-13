<#
.SYNOPSIS
  Baut das private Forever-UI-Bundle: die Suite plus alle Addons aus bundle/addons.json.

.DESCRIPTION
  - source "github": laedt das neueste Release-Zip des Repos (zwischengespeichert in .release/downloads)
  - source "manual": nimmt alle Zips aus bundle/manual/ (z. B. von CurseForge geladen)
  - kopiert die Suite-Addons (ForeverUI*) dazu (vorher tools/fetch-libs.sh)
  - prueft, ob jedes Addon aus der Liste da ist und ob seine TOC fuer WoW Forever (Interface 160xx) markiert ist
  - Ergebnis: .release/bundle/ (Ordner) und .release/ForeverUI-Bundle.zip

  Nur fuer den privaten Gebrauch. Das Bundle enthaelt fremde Addons und darf nicht veroeffentlicht werden.

.PARAMETER AddOnsPath
  Optional: kopiert das Bundle direkt in diesen AddOns-Ordner. Vorhandene Ordner gleichen Namens
  werden ersetzt (gespeicherte Einstellungen liegen in WTF\ und bleiben erhalten). Per Junction
  verlinkte Ordner (tools/link-addons.ps1) werden nicht angefasst.

.PARAMETER Offline
  Laedt nichts herunter, nutzt nur bereits zwischengespeicherte Release-Zips.

.PARAMETER ImportFrom
  Optional: AddOns-Ordner einer bestehenden Installation. Fuer jedes "manual"-Addon, fuer das noch
  kein bundle\manual\<Ordner>.zip existiert, wird der installierte Stand (Ordner plus extraFolders)
  als Zip nach bundle\manual\ uebernommen. Der Ordner selbst wird dabei nur gelesen.

.EXAMPLE
  .\tools\bundle.ps1
  .\tools\bundle.ps1 -AddOnsPath "<WoW-Ordner>\_forever_\Interface\AddOns"
  .\tools\bundle.ps1 -ImportFrom "<WoW-Ordner>\_forever_\Interface\AddOns"
#>
param(
    [string]$AddOnsPath,
    [switch]$Offline,
    [string]$ImportFrom
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = Split-Path -Parent $PSScriptRoot
$release = Join-Path $root '.release'
$downloads = Join-Path $release 'downloads'
$extractRoot = Join-Path $release 'extract'
$bundle = Join-Path $release 'bundle'
$zipPath = Join-Path $release 'ForeverUI-Bundle.zip'
$manualDir = Join-Path $root 'bundle\manual'
$suiteAddons = @('ForeverUI', 'ForeverUI_Options', 'ForeverUI_Skins', 'ForeverUI_Fader', 'ForeverUI_Extras')

$manifest = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'bundle\addons.json') | ConvertFrom-Json
$warnings = New-Object System.Collections.Generic.List[string]
$origin = @{}   # Ordnername -> Herkunft (fuer Doppelungs-Warnungen)

if ($AddOnsPath -and -not ($AddOnsPath.TrimEnd('\', '/') -match '[\\/]Interface[\\/]AddOns$')) {
    throw "AddOnsPath muss auf ...\Interface\AddOns enden: $AddOnsPath"
}

# --- Hilfsfunktionen -------------------------------------------------------------

# Entpackt ein Zip in einen eigenen, frischen Ordner und uebernimmt dessen Addon-Ordner ins Bundle.
# Mit onlyForever im Manifest werden Zusatzordner ohne Forever-TOC weggelassen (z. B. Retail-Raids von BigWigs).
function Add-ZipToBundle([string]$zip, [string]$label, $addon = $null) {
    $name = [IO.Path]::GetFileNameWithoutExtension($zip)
    $target = Join-Path $extractRoot $name
    if (Test-Path $target) { Remove-Item $target -Recurse -Force }
    # .NET prueft dabei, dass keine Datei ausserhalb von $target landet
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $target)

    $folders = @(Get-ChildItem $target -Directory)
    if ($folders.Count -eq 0) {
        $warnings.Add("$label enthaelt keine Addon-Ordner: $zip")
        return
    }
    $skipped = 0
    foreach ($folder in $folders) {
        if ($addon -and $addon.onlyForever -and $folder.Name -ne $addon.folder) {
            $toc = Get-ActiveToc $folder.FullName
            if ($toc -and -not (Test-ForeverToc $toc)) {
                $skipped++
                continue
            }
        }
        Copy-AddonFolder $folder.FullName $label
    }
    if ($skipped -gt 0) { Write-Host "      ($skipped Ordner ohne Forever-TOC weggelassen)" }
}

function Copy-AddonFolder([string]$source, [string]$label) {
    $name = Split-Path $source -Leaf
    $dest = Join-Path $bundle $name
    if ($origin.ContainsKey($name)) {
        $warnings.Add("Ordner $name kommt doppelt vor ($($origin[$name]) und $label); $label gewinnt.")
        Remove-Item -LiteralPath $dest -Recurse -Force
    }
    Copy-Item -LiteralPath $source $dest -Recurse
    $origin[$name] = $label
}

# Laedt das neueste Release-Zip eines GitHub-Repos (oder nimmt die zwischengespeicherte Datei)
function Get-GitHubReleaseZip($addon) {
    $pattern = if ($addon.asset) { $addon.asset } else { '\.zip$' }

    if ($Offline) {
        $cached = Get-ChildItem $downloads -Filter '*.zip' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like "$($addon.folder)*" } |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if (-not $cached) { throw "Offline: kein zwischengespeichertes Zip fuer $($addon.title)" }
        return $cached.FullName
    }

    $rel = Invoke-RestMethod "https://api.github.com/repos/$($addon.repo)/releases/latest"
    $asset = $rel.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
    if (-not $asset) { throw "Kein passendes Zip im Release $($rel.tag_name) von $($addon.repo)" }

    $file = Join-Path $downloads $asset.name
    if (-not (Test-Path $file)) {
        Write-Host "  lade $($asset.name)"
        Invoke-WebRequest $asset.browser_download_url -OutFile $file -UseBasicParsing
    }
    $age = (New-TimeSpan -Start ([datetime]$rel.published_at) -End (Get-Date)).Days
    if ($age -gt 365) {
        $warnings.Add("$($addon.title): neuestes GitHub-Release ist $age Tage alt ($($rel.tag_name)).")
    }
    return $file
}

# Welche TOC nimmt der Forever-Client? Spielspezifisch vor Familie vor Standard.
function Get-ActiveToc([string]$dir) {
    $name = Split-Path $dir -Leaf
    foreach ($suffix in '_Forever', '_Camelot', '-Forever', '_Mainline', '-Mainline', '') {
        $path = Join-Path $dir "$name$suffix.toc"
        if (Test-Path -LiteralPath $path) { return $path }
    }
    return $null
}

function Test-ForeverToc([string]$toc) {
    $match = Select-String -LiteralPath $toc -Pattern '^##\s*Interface:\s*(.+)$' | Select-Object -First 1
    if (-not $match) { return $false }
    $versions = $match.Matches[0].Groups[1].Value -split ',' | ForEach-Object { $_.Trim() }
    return [bool]($versions | Where-Object { $_ -match '^160\d\d$' })
}

# --- Bundle bauen ----------------------------------------------------------------

foreach ($dir in $downloads, $extractRoot) { New-Item -ItemType Directory -Force $dir | Out-Null }
foreach ($old in $bundle, $zipPath) { if (Test-Path $old) { Remove-Item $old -Recurse -Force } }
New-Item -ItemType Directory -Force $bundle | Out-Null

if ($ImportFrom) {
    if (-not (Test-Path $ImportFrom)) { throw "ImportFrom-Ordner nicht gefunden: $ImportFrom" }
    Write-Host "Import aus ${ImportFrom}:"
    $staging = Join-Path $release 'import'
    New-Item -ItemType Directory -Force $manualDir | Out-Null
    foreach ($addon in $manifest.addons | Where-Object { $_.source -eq 'manual' }) {
        $zip = Join-Path $manualDir "$($addon.folder).zip"
        if (Test-Path -LiteralPath $zip) {
            Write-Host "  --  $($addon.title) (Zip liegt schon in bundle\manual)"
            continue
        }
        $folders = @($addon.folder) + @($addon.extraFolders | Where-Object { $_ })
        $missingFolders = @($folders | Where-Object { -not (Test-Path -LiteralPath (Join-Path $ImportFrom $_)) })
        if ($missingFolders.Count -gt 0) {
            $warnings.Add("Import $($addon.title): nicht installiert ($($missingFolders -join ', ')).")
            Write-Host "  !!  $($addon.title)"
            continue
        }
        if (Test-Path $staging) { Remove-Item $staging -Recurse -Force }
        New-Item -ItemType Directory -Force $staging | Out-Null
        foreach ($folder in $folders) {
            Copy-Item -LiteralPath (Join-Path $ImportFrom $folder) (Join-Path $staging $folder) -Recurse
        }
        [IO.Compression.ZipFile]::CreateFromDirectory($staging, $zip)
        Write-Host "  ok  $($addon.title)"
    }
    if (Test-Path $staging) { Remove-Item $staging -Recurse -Force }
}

Write-Host 'GitHub-Releases:'
foreach ($addon in $manifest.addons | Where-Object { $_.source -eq 'github' }) {
    try {
        $zip = Get-GitHubReleaseZip $addon
        Write-Host "  ok  $($addon.title)"
        Add-ZipToBundle $zip $addon.title $addon
    } catch {
        $warnings.Add("$($addon.title): $($_.Exception.Message)")
        Write-Host "  !!  $($addon.title)"
    }
}

Write-Host 'Manuelle Zips:'
$manualZips = @(Get-ChildItem $manualDir -Filter '*.zip' -ErrorAction SilentlyContinue)
foreach ($zip in $manualZips) {
    Add-ZipToBundle $zip.FullName $zip.Name
    Write-Host "  ok  $($zip.Name)"
}
if ($manualZips.Count -eq 0) { Write-Host '  (keine in bundle\manual)' }

Write-Host 'Suite:'
if (-not (Test-Path (Join-Path $root 'ForeverUI\Libs\Ace3'))) {
    throw 'Bibliotheken fehlen. Erst "bash tools/fetch-libs.sh" ausfuehren.'
}
foreach ($name in $suiteAddons) {
    Copy-AddonFolder (Join-Path $root $name) 'Forever UI'
    Write-Host "  ok  $name"
}

# --- Pruefen ---------------------------------------------------------------------

$missing = @($manifest.addons | Where-Object { -not (Test-Path -LiteralPath (Join-Path $bundle $_.folder)) })

$notForever = New-Object System.Collections.Generic.List[string]
foreach ($dir in Get-ChildItem $bundle -Directory) {
    $toc = Get-ActiveToc $dir.FullName
    if ($toc -and -not (Test-ForeverToc $toc)) { $notForever.Add($dir.Name) }
}

[IO.Compression.ZipFile]::CreateFromDirectory($bundle, $zipPath)

# --- Optional installieren -------------------------------------------------------

if ($AddOnsPath) {
    if (-not (Test-Path $AddOnsPath)) { throw "AddOns-Ordner nicht gefunden: $AddOnsPath" }
    Write-Host "Installiere nach $AddOnsPath"
    foreach ($dir in Get-ChildItem $bundle -Directory) {
        $target = Join-Path $AddOnsPath $dir.Name
        if (Test-Path -LiteralPath $target) {
            $item = Get-Item -LiteralPath $target -Force
            if ($item.LinkType -eq 'Junction') {
                Write-Host "  uebersprungen (Junction): $($dir.Name)"
                continue
            }
            Remove-Item -LiteralPath $target -Recurse -Force
        }
        Copy-Item -LiteralPath $dir.FullName $target -Recurse
    }
}

# --- Bericht ---------------------------------------------------------------------

$count = @(Get-ChildItem $bundle -Directory).Count
Write-Host ''
Write-Host "Fertig: $count Addon-Ordner in $bundle"
Write-Host "Zip:    $zipPath"

if ($missing.Count -gt 0) {
    Write-Host ''
    Write-Host "Fehlen noch ($($missing.Count)) - Zip nach bundle\manual legen:" -ForegroundColor Yellow
    foreach ($addon in $missing) {
        $hint = if ($addon.url) { $addon.url } else { 'auf CurseForge suchen' }
        Write-Host "  - $($addon.title) [$($addon.folder)]  $hint"
    }
}
if ($notForever.Count -gt 0) {
    Write-Host ''
    Write-Host 'Nicht fuer WoW Forever (Interface 160xx) markiert, laufen evtl. nur mit "Veraltete AddOns laden":' -ForegroundColor Yellow
    Write-Host ('  ' + ($notForever -join ', '))
}
if ($AddOnsPath) {
    $inBundle = @{}
    foreach ($dir in Get-ChildItem $bundle -Directory) { $inBundle[$dir.Name] = $true }
    $others = @(Get-ChildItem $AddOnsPath -Directory | Where-Object { -not $inBundle.ContainsKey($_.Name) } |
        ForEach-Object { $_.Name })
    if ($others.Count -gt 0) {
        Write-Host ''
        Write-Host "Im AddOns-Ordner, aber nicht im Bundle ($($others.Count)) - Reste alter Installationen oder andere Addons:" -ForegroundColor Yellow
        Write-Host ('  ' + ($others -join ', '))
    }
}
if ($warnings.Count -gt 0) {
    Write-Host ''
    Write-Host 'Warnungen:' -ForegroundColor Yellow
    foreach ($w in $warnings) { Write-Host "  - $w" }
}
