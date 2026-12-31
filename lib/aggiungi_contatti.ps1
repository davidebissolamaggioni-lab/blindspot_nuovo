# Aggiunge a un progetto Blindspot GIA' ESISTENTE il pacchetto e i permessi
# per leggere i contatti del telefono. Da lanciare DENTRO la cartella del progetto.
param([string]$ProvaSu = '')
$ErrorActionPreference = 'Continue'
$Dest = if ($ProvaSu) { $ProvaSu } else { (Get-Location).Path }

function Ok($t)     { Write-Host "  [ok] $t" -ForegroundColor Green }
function Avviso($t) { Write-Host "  [!]  $t" -ForegroundColor Red }
function Leggi($p)  { [System.IO.File]::ReadAllText($p) }
function Scrivi($p, $t) { [System.IO.File]::WriteAllText($p, $t, (New-Object System.Text.UTF8Encoding $false)) }

if (-not (Test-Path (Join-Path $Dest 'pubspec.yaml'))) {
    Avviso "Qui non c'e' pubspec.yaml. Apri il terminale nella cartella del progetto e riprova."
    exit 1
}

# Android
$man = Join-Path $Dest 'android\app\src\main\AndroidManifest.xml'
if (Test-Path $man) {
    $x = Leggi $man
    if ($x -notmatch 'READ_CONTACTS') {
        $re = [regex]'(<manifest[^>]*>)'
        $x = $re.Replace($x, { param($m) $m.Groups[1].Value + "`n    <uses-permission android:name=`"android.permission.READ_CONTACTS`"/>" }, 1)
        Scrivi $man $x
        Ok 'Android: permesso di leggere i contatti'
    } else { Ok 'Android: permesso gia presente' }
}

# iPhone
$plist = Join-Path $Dest 'ios\Runner\Info.plist'
if (Test-Path $plist) {
    $x = Leggi $plist
    if ($x -notmatch 'NSContactsUsageDescription') {
        $idx = $x.LastIndexOf('</dict>')
        if ($idx -ge 0) {
            $blocco = "`t<key>NSContactsUsageDescription</key>`n`t<string>Serve per trovare il numero quando dici chiama e il nome di un contatto.</string>`n"
            Scrivi $plist ($x.Insert($idx, $blocco))
            Ok 'iPhone: motivazione del permesso contatti'
        }
    } else { Ok 'iPhone: motivazione gia presente' }
}

if (-not $ProvaSu) {
    & flutter pub add flutter_contacts
    if ($LASTEXITCODE -ne 0) { Avviso 'Non sono riuscito a installare il pacchetto flutter_contacts.'; exit 1 }
    & flutter pub get
    Ok 'Pacchetto flutter_contacts installato'
}
Write-Host ''
Write-Host 'Fatto. Ora avvia l''app con: flutter run' -ForegroundColor Cyan
