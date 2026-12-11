# Fabrique radar-avions.apk avec les outils du SDK Android (build-tools, android.jar) et un JDK,
# sans Gradle ni Android Studio. La page est la même index.html que la version PC.
#
#   powershell -ExecutionPolicy Bypass -File android\fabriquer-apk.ps1
#
# La clé de signature (cle-signature.jks, mot de passe dans cle-signature.txt) est créée au premier
# passage et n'est pas publiée : la garder, sinon une nouvelle version ne s'installera pas par-dessus
# l'ancienne (il faudra désinstaller d'abord).
param(
    [string]$Sdk = $(if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { Join-Path $env:LOCALAPPDATA 'Android\Sdk' }),
    [string]$Jdk = $env:JAVA_HOME
)
$ErrorActionPreference = 'Stop'
$ici = Split-Path -Parent $MyInvocation.MyCommand.Path
$racine = Split-Path -Parent $ici

function Trouver([string]$quoi, [string[]]$chemins) {
    foreach ($c in $chemins) { if ($c -and (Test-Path $c)) { return (Resolve-Path $c).Path } }
    throw "$quoi introuvable (cherché : $($chemins -join ', '))"
}
$bt = Trouver 'build-tools' (Get-ChildItem (Join-Path $Sdk 'build-tools') -Directory -ErrorAction SilentlyContinue |
        Sort-Object { [version]($_.Name -replace '[^0-9.]', '') } -Descending | ForEach-Object FullName)
$plateforme = Trouver 'android.jar' (Get-ChildItem (Join-Path $Sdk 'platforms') -Directory -ErrorAction SilentlyContinue |
        Sort-Object { [int]($_.Name -replace '\D', '') } -Descending | ForEach-Object { Join-Path $_.FullName 'android.jar' })
if (-not $Jdk) {
    $Jdk = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs\jdk') -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
}
$jbin = Trouver 'JDK (javac)' @((Join-Path "$Jdk" 'bin'))
$env:JAVA_HOME = Split-Path $jbin -Parent
$env:PATH = "$jbin;$env:PATH"
Write-Host "build-tools : $bt`nandroid.jar : $plateforme`nJDK         : $env:JAVA_HOME"

$tmp = Join-Path $ici 'build'
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $tmp 'assets'), (Join-Path $tmp 'classes'), (Join-Path $tmp 'dex'), (Join-Path $tmp 'gen') | Out-Null
Copy-Item (Join-Path $racine 'index.html') (Join-Path $tmp 'assets\index.html')

function Lancer([string]$exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "échec : $exe $($arguments -join ' ')" }
}

# 1. ressources et manifeste
$version = [int](((Get-Date).ToUniversalTime() - [datetime]'2026-01-01').TotalMinutes)
$nomVersion = (Get-Date).ToString('yyyy.MM.dd.HHmm')
Lancer (Join-Path $bt 'aapt2.exe') @('compile', '--dir', (Join-Path $ici 'res'), '-o', (Join-Path $tmp 'res.zip'))
Lancer (Join-Path $bt 'aapt2.exe') @('link', '-o', (Join-Path $tmp 'base.apk'), '-I', $plateforme,
    '--manifest', (Join-Path $ici 'AndroidManifest.xml'), '-A', (Join-Path $tmp 'assets'),
    '--java', (Join-Path $tmp 'gen'), '--min-sdk-version', '21', '--target-sdk-version', '34',
    '--version-code', "$version", '--version-name', $nomVersion, (Join-Path $tmp 'res.zip'))

# 2. code Java -> classes -> dex
$sources = @(Get-ChildItem (Join-Path $ici 'src'), (Join-Path $tmp 'gen') -Recurse -Filter *.java | ForEach-Object FullName)
Lancer (Join-Path $jbin 'javac.exe') (@('-encoding', 'UTF-8', '-source', '8', '-target', '8', '-nowarn', '-Xlint:-options',
    '-classpath', $plateforme, '-d', (Join-Path $tmp 'classes')) + $sources)
$classes = @(Get-ChildItem (Join-Path $tmp 'classes') -Recurse -Filter *.class | ForEach-Object FullName)
Lancer (Join-Path $bt 'd8.bat') (@('--release', '--min-api', '21', '--lib', $plateforme, '--output', (Join-Path $tmp 'dex')) + $classes)

# 3. dex dans l'APK, alignement, signature
Copy-Item (Join-Path $tmp 'base.apk') (Join-Path $tmp 'non-signe.apk')
Push-Location (Join-Path $tmp 'dex')
try { Lancer (Join-Path $bt 'aapt.exe') @('add', (Join-Path $tmp 'non-signe.apk'), 'classes.dex') } finally { Pop-Location }
Lancer (Join-Path $bt 'zipalign.exe') @('-f', '-p', '4', (Join-Path $tmp 'non-signe.apk'), (Join-Path $tmp 'aligne.apk'))

$cle = Join-Path $ici 'cle-signature.jks'
$mdpFichier = Join-Path $ici 'cle-signature.txt'
if (-not (Test-Path $cle)) {
    $mdp = -join ((48..57) + (65..90) + (97..122) | Get-Random -Count 24 | ForEach-Object { [char]$_ })
    Set-Content -Path $mdpFichier -Value $mdp -Encoding ASCII
    Lancer (Join-Path $jbin 'keytool.exe') @('-genkeypair', '-keystore', $cle, '-alias', 'radar-avions', '-keyalg', 'RSA',
        '-keysize', '2048', '-validity', '10000', '-storepass', $mdp, '-keypass', $mdp, '-dname', 'CN=Radar avions')
    Write-Host "Clé de signature créée : $cle (à garder, non publiée)"
}
$mdp = (Get-Content $mdpFichier -Raw).Trim()
$apk = Join-Path $ici 'radar-avions.apk'
Lancer (Join-Path $bt 'apksigner.bat') @('sign', '--ks', $cle, '--ks-pass', "pass:$mdp", '--key-pass', "pass:$mdp",
    '--out', $apk, (Join-Path $tmp 'aligne.apk'))
Lancer (Join-Path $bt 'apksigner.bat') @('verify', $apk)
Remove-Item (Join-Path $ici 'radar-avions.apk.idsig') -ErrorAction SilentlyContinue
Remove-Item $tmp -Recurse -Force
# numéro de version, repris par l'étiquette de la release GitHub (v + ce numéro) pour Obtainium
[IO.File]::WriteAllText((Join-Path $ici 'version.txt'), $nomVersion)
Write-Host "APK prête : $apk ($([int]((Get-Item $apk).Length / 1024)) Ko, version $nomVersion)"
Write-Host "Pour la publier : commit, puis  git tag v$nomVersion  et pousser l'étiquette (voir README)."
