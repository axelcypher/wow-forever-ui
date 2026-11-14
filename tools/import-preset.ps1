<#
.SYNOPSIS
  Uebernimmt die im Admin-Addon erfasste Voreinstellung in die Suite.

.DESCRIPTION
  Liest ForeverUIAdminPreset aus den SavedVariables des Admin-Addons
  (WTF\Account\<Konto>\SavedVariables\ForeverUI_Admin.lua) und schreibt daraus
  ForeverUI\Presets\Default.lua. Vorher im Spiel: /fuiadmin -> "Erfassen und neu laden".

.PARAMETER WoWPath
  Ordner der WoW-Forever-Installation, z. B. "<WoW-Ordner>\_forever_".

.PARAMETER Account
  Optional: Name des Kontoordners unter WTF\Account. Ohne Angabe wird die zuletzt
  geschriebene Datei genommen.

.EXAMPLE
  .\tools\import-preset.ps1 -WoWPath "<WoW-Ordner>\_forever_"
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$WoWPath,
    [string]$Account
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$target = Join-Path $root 'ForeverUI\Presets\Default.lua'
$accounts = Join-Path $WoWPath 'WTF\Account'

if (-not (Test-Path $accounts)) { throw "WTF\Account nicht gefunden unter: $WoWPath" }

$candidates = Get-ChildItem $accounts -Directory |
    Where-Object { -not $Account -or $_.Name -eq $Account } |
    ForEach-Object { Get-Item -LiteralPath (Join-Path $_.FullName 'SavedVariables\ForeverUI_Admin.lua') -ErrorAction SilentlyContinue } |
    Where-Object { $_ } |
    Sort-Object LastWriteTime -Descending

if (-not $candidates) {
    throw 'Keine SavedVariables des Admin-Addons gefunden. Im Spiel /fuiadmin -> "Erfassen und neu laden".'
}
$file = $candidates[0]
Write-Host "Quelle: $($file.FullName) (geschrieben $($file.LastWriteTime))"

$text = [IO.File]::ReadAllText($file.FullName, [Text.Encoding]::UTF8)
$start = [regex]::Match($text, '(?m)^ForeverUIAdminPreset = ')
if (-not $start.Success) {
    throw 'ForeverUIAdminPreset fehlt in der Datei. Im Admin-Addon erfassen und die UI neu laden.'
}
$rest = $text.Substring($start.Index + $start.Length)
# Das naechste Global beginnt am Zeilenanfang mit einem Namen; Tabellenzeilen beginnen mit [ oder }
$next = [regex]::Match($rest, '(?m)^[A-Za-z_][A-Za-z0-9_]* = ')
$table = if ($next.Success) { $rest.Substring(0, $next.Index) } else { $rest }
$table = $table.Trim()

if (-not ($table.StartsWith('{') -and $table.EndsWith('}'))) {
    throw "Unerwartetes Format der Voreinstellung (beginnt mit '$($table.Substring(0, [Math]::Min(20, $table.Length)))')."
}

$stamp = Get-Date -Format 'yyyy-MM-dd HH:mm'
$lua = "-- Automatisch erzeugt von tools/import-preset.ps1 am $stamp. Nicht von Hand bearbeiten.`n" +
    "-- Quelle: ForeverUIAdminPreset aus den SavedVariables des Admin-Addons.`n" +
    "local _, ns = ...`n" +
    "ns.FUI:RegisterPreset(" + $table + ")`n"

[IO.File]::WriteAllText($target, $lua, (New-Object Text.UTF8Encoding $false))

$sizeKB = [Math]::Round((Get-Item $target).Length / 1KB, 1)
Write-Host "Geschrieben: $target ($sizeKB KB)"
foreach ($part in @('suite', 'editMode', 'addons')) {
    $found = [regex]::IsMatch($table, '(?m)^\["' + $part + '"\] = ')
    Write-Host ("  {0,-9} {1}" -f $part, $(if ($found) { 'enthalten' } else { '-' }))
}
if ($sizeKB -gt 1024) {
    Write-Warning 'Die Voreinstellung ist groesser als 1 MB. Pruefe, ob ein Addon grosse Datenmengen mitbringt.'
}
