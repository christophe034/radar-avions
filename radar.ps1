<#
  Radar d'avions autonome : relais local.

  Sert la page index.html et relaie les positions d'avions d'adsb.lol (ou d'adsb.fi en secours).
  Ces deux services n'autorisent pas les appels directs depuis une page web (pas d'en-têtes
  CORS) : la page passe donc par ce relais. Rien à installer, PowerShell de Windows suffit.
  N'écoute que sur localhost : rien n'est visible depuis le réseau.
  Une fois par semaine, télécharge aussi la liste plane-alert-db des appareils intéressants
  (militaires, police, gouvernements, historiques… ; github.com/sdr-enthusiasts/plane-alert-db,
  ODbL) et signale à la page ceux qui sont dans les parages.

    powershell -ExecutionPolicy Bypass -File radar.ps1 [-Port 8777] [-SansNavigateur]

  (le plus simple : double-clic sur « Lancer le radar.cmd »). Ctrl+C pour arrêter.
#>
param([int]$Port = 8777, [switch]$SansNavigateur)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ici = Split-Path -Parent $MyInvocation.MyCommand.Path
$inv = [Globalization.CultureInfo]::InvariantCulture

# Seuls fichiers servis (pas d'accès au reste du disque)
$fichiers = @{ '/' = 'index.html'; '/index.html' = 'index.html' }

# Même format de réponse (readsb) ; on passe à la suivante si l'une refuse (429…)
$sources = @(
    @{ nom = 'adsb.lol'; url = 'https://api.adsb.lol/v2/point/{0}/{1}/{2}'; pause = [DateTime]::MinValue; refus = 0; dernier = [DateTime]::MinValue },
    @{ nom = 'adsb.fi';  url = 'https://opendata.adsb.fi/api/v2/lat/{0}/lon/{1}/dist/{2}'; pause = [DateTime]::MinValue; refus = 0; dernier = [DateTime]::MinValue }
)
# Relevés gardés par zone (plusieurs onglets ne se volent pas le cache) ; au plus un appel toutes les
# 3 s par source ; après un refus « trop de demandes » (429), la source est laissée en pause 30 s,
# puis 1, 2, 4 min… (5 min au plus) et, pendant ce temps, on sert le dernier relevé de la zone.
$caches = @{}
$ESPACE_S = 3
# Source en cours, dernier relevé (gardé 10 s : plusieurs onglets ne multiplient pas les appels)
$etat = @{ source = 0; depuis = [DateTime]::MinValue; cle = ''; quand = [DateTime]::MinValue; corps = $null; nom = '' }

# Liste plane-alert-db : hex OACI -> « Catégorie · Exploitant »
$listeUrl = 'https://raw.githubusercontent.com/sdr-enthusiasts/plane-alert-db/main/plane-alert-db.csv'
$listeFichier = Join-Path $ici 'plane-alert-db.csv'
$liste = @{ table = @{}; chargee = [DateTime]::MinValue }

function Update-Liste {
    if (((Get-Date) - $liste.chargee).TotalHours -lt 1) { return }
    $liste.chargee = Get-Date
    $vieux = -not (Test-Path $listeFichier) -or ((Get-Date) - (Get-Item $listeFichier).LastWriteTime).TotalDays -gt 7
    if ($vieux) {
        try {
            $octets = Get-Url $listeUrl 60000
            if ([Text.Encoding]::ASCII.GetString($octets, 0, 5) -ne '$ICAO') { throw 'fichier inattendu' }
            [IO.File]::WriteAllBytes($listeFichier, $octets)
            Write-Journal "liste plane-alert-db téléchargée ($([int]($octets.Length / 1024)) Ko)"
        } catch { Write-Journal "liste plane-alert-db non téléchargée : $($_.Exception.Message)" }
    }
    if (-not (Test-Path $listeFichier)) { return }
    $t = @{}
    foreach ($l in (Import-Csv -Path $listeFichier -Encoding UTF8)) {
        $hex = ('' + $l.'$ICAO').Trim().ToLowerInvariant()
        if ($hex) { $t[$hex] = (@(('' + $l.Category).Trim(), ('' + $l.'$Operator').Trim()) | Where-Object { $_ }) -join ' · ' }
    }
    $liste.table = $t
}

# Les avions du relevé qui sont dans la liste, en JSON encodé pour un en-tête HTTP
function Get-ListeEnTete([byte[]]$corps) {
    try { Update-Liste } catch { Write-Journal "liste illisible : $($_.Exception.Message)" }
    if ($liste.table.Count -eq 0) { return '' }
    $texte = [Text.Encoding]::UTF8.GetString($corps)
    $trouves = @()
    foreach ($m in [regex]::Matches($texte, '"hex"\s*:\s*"~?([0-9a-fA-F]{6})"')) {
        $h = $m.Groups[1].Value.ToLowerInvariant()
        if ($liste.table.ContainsKey($h)) {
            $trouves += '"' + $h + '":"' + ($liste.table[$h] -replace '\\', '\\' -replace '"', '\"') + '"'
        }
    }
    if (-not $trouves) { return '' }
    return [Uri]::EscapeDataString('{' + ($trouves -join ',') + '}')
}

function Write-Journal([string]$texte) {
    Write-Host ((Get-Date).ToString('HH:mm:ss') + '  ' + $texte)
}

function Get-Url([string]$url, [int]$delai = 15000) {
    $req = [Net.HttpWebRequest]::Create($url)
    $req.Timeout = $delai
    $req.UserAgent = 'radar-avions/1.0'
    $req.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
    $rep = $req.GetResponse()
    try {
        $tampon = New-Object IO.MemoryStream
        $rep.GetResponseStream().CopyTo($tampon)
        return , $tampon.ToArray()
    } finally { $rep.Close() }
}

function Use-Cache($c) {
    $etat.corps = $c.corps; $etat.quand = $c.quand; $etat.nom = $c.nom
}

function Update-Avions([double]$lat, [double]$lon, [int]$nm) {
    $la = $lat.ToString('F4', $inv); $lo = $lon.ToString('F4', $inv)
    $cle = "$la/$lo/$nm"
    $maintenant = Get-Date
    $c = $caches[$cle]
    if ($c -and ($maintenant - $c.quand).TotalSeconds -lt 10) { Use-Cache $c; return }
    if ($etat.source -ne 0 -and ($maintenant - $etat.depuis).TotalMinutes -ge 10) { $etat.source = 0 }
    $erreur = $null
    for ($essai = 0; $essai -lt $sources.Count; $essai++) {
        $s = $sources[($etat.source + $essai) % $sources.Count]
        if ($maintenant -lt $s.pause) { $erreur = "$($s.nom) en pause encore $([int]($s.pause - $maintenant).TotalSeconds) s (trop de demandes)"; continue }
        if (($maintenant - $s.dernier).TotalSeconds -lt $ESPACE_S) { $erreur = "$($s.nom) : appel trop rapproché"; continue }
        $s.dernier = $maintenant
        try {
            $corps = Get-Url ($s.url -f $la, $lo, $nm)
            $s.refus = 0
            $caches[$cle] = @{ corps = $corps; quand = Get-Date; nom = $s.nom }
            foreach ($k in @($caches.Keys)) { if (((Get-Date) - $caches[$k].quand).TotalMinutes -gt 5) { $caches.Remove($k) } }
            Use-Cache $caches[$cle]
            return
        } catch {
            $ex = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
            $erreur = "$($s.nom) : $($ex.Message)"
            $code = 0
            if ($ex.Response) { $code = [int]$ex.Response.StatusCode }
            if ($code -eq 429) {
                $s.refus++
                $attente = [Math]::Min(300, 30 * [Math]::Pow(2, $s.refus - 1))
                $s.pause = (Get-Date).AddSeconds($attente)
                Write-Journal "$($s.nom) : trop de demandes (429), pause de $attente s"
            } else {
                Write-Journal "source refusée, $erreur"
            }
            if ($s -eq $sources[$etat.source]) { $etat.source = ($etat.source + 1) % $sources.Count; $etat.depuis = Get-Date }
        }
    }
    # aucune source disponible : le dernier relevé de cette zone, s'il a moins de 3 min
    if ($c -and ($maintenant - $c.quand).TotalMinutes -lt 3) { Use-Cache $c; return }
    throw $erreur
}

# Recherche d'un vol partout dans le monde : indicatif (AFR7503), immatriculation (F-HZUS) ou code hex
$recherches = @{
    'adsb.lol' = @{ callsign = 'https://api.adsb.lol/v2/callsign/{0}'; reg = 'https://api.adsb.lol/v2/reg/{0}'; hex = 'https://api.adsb.lol/v2/hex/{0}' }
    'adsb.fi'  = @{ callsign = 'https://opendata.adsb.fi/api/v2/callsign/{0}'; reg = 'https://opendata.adsb.fi/api/v2/registration/{0}'; hex = 'https://opendata.adsb.fi/api/v2/hex/{0}' }
}
function Find-Vol([string]$q) {
    $q = $q.Trim().ToUpperInvariant()
    if ($q -notmatch '^[A-Z0-9-]{2,10}$') { return $null }
    $sortes = @('callsign')
    if ($q -match '-' -or $q -match '^N[0-9]') { $sortes = @('reg', 'callsign') } else { $sortes += 'reg' }
    if ($q -match '^[0-9A-F]{6}$') { $sortes = @('hex') + $sortes }
    foreach ($s in $sources) {
        if ((Get-Date) -lt $s.pause) { continue }
        foreach ($sorte in $sortes) {
            $val = if ($sorte -eq 'hex') { $q.ToLowerInvariant() } else { $q }
            try {
                $corps = Get-Url ($recherches[$s.nom][$sorte] -f [Uri]::EscapeDataString($val))
                $texte = [Text.Encoding]::UTF8.GetString($corps)
                if ($texte -match '"lat"\s*:') { return $corps }
            } catch {
                $ex = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
                if ($ex.Response -and [int]$ex.Response.StatusCode -eq 429) { $s.pause = (Get-Date).AddSeconds(30); break }
            }
        }
    }
    return [Text.Encoding]::UTF8.GetBytes('{"ac":[]}')
}

# Urgences dans le monde entier (codes 7700, 7600, 7500), gardées 60 s : {"r":[réponse 7700, 7600, 7500]}
$urgences = @{ quand = [DateTime]::MinValue; corps = $null }
$sqkUrl = @{ 'adsb.lol' = 'https://api.adsb.lol/v2/sqk/{0}'; 'adsb.fi' = 'https://opendata.adsb.fi/api/v2/sqk/{0}' }
function Get-Urgences {
    if ($urgences.corps -and ((Get-Date) - $urgences.quand).TotalSeconds -lt 60) { return $urgences.corps }
    $parts = @()
    foreach ($code in '7700', '7600', '7500') {
        $morceau = '{"ac":[]}'
        foreach ($s in $sources) {
            if ((Get-Date) -lt $s.pause) { continue }
            try { $morceau = [Text.Encoding]::UTF8.GetString((Get-Url ($sqkUrl[$s.nom] -f $code))); break }
            catch {
                $ex = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
                if ($ex.Response -and [int]$ex.Response.StatusCode -eq 429) { $s.pause = (Get-Date).AddSeconds(30) }
            }
        }
        $parts += $morceau
    }
    $urgences.corps = [Text.Encoding]::UTF8.GetBytes('{"r":[' + ($parts -join ',') + ']}')
    $urgences.quand = Get-Date
    return $urgences.corps
}

# Météo d'un aéroport (METAR, aviationweather.gov, sans CORS), gardée 10 min par aéroport
$metars = @{}
function Get-Metar([string]$id) {
    $id = $id.Trim().ToUpperInvariant()
    if ($id -notmatch '^[A-Z0-9]{3,4}$') { return $null }
    $c = $metars[$id]
    if ($c -and ((Get-Date) - $c.quand).TotalMinutes -lt 10) { return $c.corps }
    try { $corps = Get-Url ('https://aviationweather.gov/api/data/metar?format=json&ids=' + $id) } catch { $corps = [Text.Encoding]::UTF8.GetBytes('[]') }
    if ($corps.Length -eq 0) { $corps = [Text.Encoding]::UTF8.GetBytes('[]') }
    $metars[$id] = @{ quand = Get-Date; corps = $corps }
    return $corps
}

function Send-Reponse($ctx, [int]$code, [byte[]]$corps, [string]$type, [hashtable]$entetes = @{}) {
    $r = $ctx.Response
    $r.StatusCode = $code
    $r.ContentType = $type
    $r.Headers['Cache-Control'] = 'no-store'
    foreach ($k in $entetes.Keys) { $r.Headers[$k] = $entetes[$k] }
    $r.ContentLength64 = $corps.Length
    if ($ctx.Request.HttpMethod -ne 'HEAD') { $r.OutputStream.Write($corps, 0, $corps.Length) }   # HEAD : en-têtes seuls
    $r.OutputStream.Close()
}

function Send-Texte($ctx, [int]$code, [string]$texte) {
    Send-Reponse $ctx $code ([Text.Encoding]::UTF8.GetBytes($texte)) 'text/plain; charset=utf-8'
}

function Invoke-Requete($ctx) {
    $chemin = $ctx.Request.Url.AbsolutePath
    if ('GET', 'HEAD' -notcontains $ctx.Request.HttpMethod) { Send-Texte $ctx 405 'méthode non prise en charge'; return }
    if ($fichiers.ContainsKey($chemin)) {
        $octets = [IO.File]::ReadAllBytes((Join-Path $ici $fichiers[$chemin]))
        Send-Reponse $ctx 200 $octets 'text/html; charset=utf-8'
        return
    }
    if ($chemin -eq '/api/vol') {
        $r = Find-Vol ([string]$ctx.Request.QueryString['q'])
        if ($r) { Send-Reponse $ctx 200 $r 'application/json' } else { Send-Texte $ctx 400 'recherche invalide' }
        return
    }
    if ($chemin -eq '/api/urgences') { Send-Reponse $ctx 200 (Get-Urgences) 'application/json'; return }
    if ($chemin -eq '/api/metar') {
        $r = Get-Metar ([string]$ctx.Request.QueryString['ids'])
        if ($r) { Send-Reponse $ctx 200 $r 'application/json' } else { Send-Texte $ctx 400 'code invalide' }
        return
    }
    if ($chemin -ne '/api/avions') { Send-Texte $ctx 404 'introuvable'; return }

    $q = $ctx.Request.QueryString
    [double]$lat = 0; [double]$lon = 0; [int]$nm = 0
    $ok = [double]::TryParse($q['lat'], [Globalization.NumberStyles]::Float, $inv, [ref]$lat) -and
          [double]::TryParse($q['lon'], [Globalization.NumberStyles]::Float, $inv, [ref]$lon) -and
          [int]::TryParse($q['nm'], [ref]$nm)
    if (-not $ok -or [Math]::Abs($lat) -gt 90 -or [Math]::Abs($lon) -gt 180) {
        Send-Texte $ctx 400 'paramètres lat, lon, nm attendus'; return
    }
    $nm = [Math]::Max(1, [Math]::Min(250, $nm))
    try {
        Update-Avions $lat $lon $nm
        $entetes = @{ 'X-Radar-Source' = $etat.nom }
        $l = Get-ListeEnTete $etat.corps
        if ($l) { $entetes['X-Radar-Liste'] = $l }
        Send-Reponse $ctx 200 $etat.corps 'application/json' $entetes
    } catch {
        Send-Texte $ctx 502 "$($_.Exception.Message)"
    }
}

$ecoute = New-Object Net.HttpListener
$ecoute.Prefixes.Add("http://localhost:$Port/")
try {
    $ecoute.Start()
} catch {
    Write-Journal "Le port $Port est déjà pris : le radar tourne sans doute déjà dans une autre fenêtre."
    if (-not $SansNavigateur) { Start-Process "http://localhost:$Port/" }
    exit 1
}
Write-Journal "Radar d'avions : http://localhost:$Port/   (Ctrl+C ou fermer la fenêtre pour arrêter)"
if (-not $SansNavigateur) { Start-Process "http://localhost:$Port/" }

try {
    while ($ecoute.IsListening) {
        $attente = $ecoute.BeginGetContext($null, $null)
        while (-not $attente.AsyncWaitHandle.WaitOne(500)) { }    # laisse passer Ctrl+C
        $ctx = $ecoute.EndGetContext($attente)
        try { Invoke-Requete $ctx } catch {
            Write-Journal "erreur : $($_.Exception.Message)"
            try { Send-Texte $ctx 500 'erreur du relais' } catch { }
        }
    }
} finally {
    $ecoute.Stop()
}
