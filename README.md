# Radar avions (version autonome)

Radar des avions autour d'un lieu, dans n'importe quel navigateur, sans PhoneBox et sans rien installer
sur Windows : il suffit de PowerShell, présent sur tous les Windows.

![Radar autour de Calais, fond sombre](docs/radar-calais.jpg)

![Radar autour de Paris](docs/radar-paris.jpg)

## Lancer

1. Télécharger le dossier (bouton vert **Code** → **Download ZIP**, puis « Extraire tout »), et le copier où vous voulez (clé USB, OneDrive, PC du bureau…).
2. Double-cliquer sur **`Lancer le radar.cmd`**. Une fenêtre « Radar avions » s'ouvre, puis le radar
   s'affiche dans le navigateur (`http://localhost:8777/`).
3. Au premier lancement, choisir le lieu : taper une ville ou une adresse puis **Chercher** (ou
   Entrée), le bouton **Ma position**, ou entrer latitude et longitude à la main.
   La recherche passe par Nominatim, le géocodeur d'OpenStreetMap.

Fermer la fenêtre « Radar avions » arrête le radar.

## Sur Android

Une petite appli (APK, 70 Ko) affiche la même page, avec le relais intégré : pas de PC nécessaire,
elle marche en 4G comme en Wi-Fi.

L'appli n'est pas sur le Play Store ; deux façons de l'installer :

- **Avec mises à jour automatiques (conseillé)** : installer [Obtainium](https://github.com/ImranR98/Obtainium)
  (son APK est dans ses *Releases*), puis **Ajouter une appli** → URL
  `https://github.com/christophe034/radar-avions` → **Ajouter** → **Installer**. Obtainium surveille les
  [releases](https://github.com/christophe034/radar-avions/releases) de ce dépôt et propose chaque
  nouvelle version.
- **À la main** : sur le téléphone, télécharger
  [`radar-avions.apk`](https://github.com/christophe034/radar-avions/releases/latest) (dernière release),
  l'ouvrir et autoriser l'installation depuis le navigateur (« sources inconnues ») pour cette fois.

Puis lancer **Radar avions** et choisir le lieu comme sur PC. Une version déjà installée à la main se
met à jour par Obtainium sans désinstaller (même signature).

Au doigt : **un doigt** fait glisser la carte, **deux doigts** pincent pour la portée, un appui choisit
un avion ou un aéroport ; les **jumelles** (en haut, à côté de ⚙) : tenez le téléphone droit et visez un
avion dans le ciel, l'appli dit lequel c'est (indicatif, trajet, altitude, distance) grâce à la boussole
et à l'inclinaison du téléphone ; sinon elle indique où tourner (« ← à gauche 12°, ↑ plus haut 8° »).
La boussole a parfois besoin d'un « 8 » dessiné avec le téléphone pour se caler ; **◎** centre la carte sur ta position (à sa place, ⌂ ramène ensuite au lieu choisi) ; en haut, trois pastilles changent le fond, le filtre et le nombre d'avions
(le choix s'affiche un instant) ; le bouton **Retour** ferme la fiche (ou l'aide, les réglages), puis revient
au lieu, puis quitte. Android 5 et plus récents (les très vieux navigateurs intégrés, comme celui des
Xperia E5, ne font pas tourner la page).

L'APK se fabrique sur Windows avec `android\fabriquer-apk.ps1`, à partir du SDK Android (build-tools
et `android.jar`) et d'un JDK, sans Gradle. Le code de l'appli est dans `android/src` : une page
(WebView) et `Relais.java`, l'équivalent de `radar.ps1`.

**Publier une version** (pour Obtainium) :

1. `powershell -ExecutionPolicy Bypass -File android\fabriquer-apk.ps1` : fabrique et signe l'APK et
   écrit son numéro dans `android/version.txt` (par exemple `2026.12.11.2100`).
2. Commiter `android/radar-avions.apk` et `android/version.txt`.
3. `git tag v2026.12.11.2100` (le même numéro, précédé de `v`), puis `git push` et
   `git push origin v2026.12.11.2100`.

L'action GitHub `.github/workflows/release.yml` crée alors la release avec l'APK ; elle refuse une
étiquette qui ne correspond pas à `version.txt`. La clé de signature (`android/cle-signature.jks` et
`cle-signature.txt`, hors dépôt) doit rester la même d'une version à l'autre.

## Utilisation

- **?** (ou la touche `?`) : aide condensée dans la page (commandes, couleurs, repères, réglages).
- **⚙ Réglages** : lieu, alertes, **langue** (français / English) et **thème** (sombre / clair).
  La langue est choisie au premier lancement d'après celle du navigateur ou du téléphone.
- **Recherche** (en haut à droite, ou touche `/`) : un aéroport du monde entier par code ou nom
  (MPL, LFMT, Orly…), un **vol en cours** par indicatif (AFR7503), immatriculation (F-HZUS) ou code
  hex, ou un lieu. Le choix centre la carte et ouvre la fiche ; un vol est **suivi** (la carte reste
  centrée dessus) jusqu'à fermer sa fiche, déplacer la carte ou revenir avec **⌂**.
- **+ / −**, la molette ou les touches `+` et `-` : portée de 3 à 450 km (450 km : limite des sources).
- Les **trois boutons ronds** sous ⚙ et ? (en haut à droite, hors du radar ; le choix s'affiche un
  instant) :
- **Sombre / Gris / Satellite / Relief / Plan / Contours** : fond de carte, un clic pour passer
  au suivant (le choix est gardé).
- **En vol / Tous / < 3 000 m / > 3 000 m** : quels avions afficher ; **max 32** : combien au plus (8 à 128).
- **☂ Pluie** (à gauche, sous ◎) : affiche ou retire le radar météo par-dessus la carte (dernière image, relue toutes les
  5 minutes ; l'heure de l'image est dans les crédits). Le choix est gardé.
- **Clic droit maintenu** sur la carte : on la fait glisser, les avions sont recherchés autour du
  nouveau centre. Le bouton **⌂** (ou la touche `Origine`) revient au lieu des réglages, qui ne change pas.
- Clic sur un avion (carte ou liste) : sa fiche (trajet, compagnie, altitude, vitesse…), **la photo
  de cet avion précis** quand planespotters.net en a une, avec la même immatriculation (clic : la page
  de la photo), et un lien vers globe.adsb.lol. Les **aéroports de départ et d'arrivée** sont cliquables : la carte
  y va et ouvre leur fiche (avec le pays). Le **type** (A320, B38M…) mène à sa fiche technique sur
  [SKYbrary](https://skybrary.aero) (Eurocontrol, en anglais) ; le petit **W** à côté, à sa page
  Wikipédia quand la désignation complète est connue.
- **Aéroports** : ceux qui ont un code IATA (MPL, CDG…) sont entourés et nommés en ambre, avec
  leurs pistes dessinées jusqu'à 100 km de portée ; les petits aérodromes (code OACI) apparaissent
  à 55 km et moins (leurs pistes à 25 km et moins) ; au-delà de 200 km, seuls les grands aéroports. **Clic sur un aéroport** : sa fiche (nom complet, codes IATA/OACI, distance,
  altitude, vols réguliers, pistes avec longueur, largeur et revêtement, liens Wikipédia,
  site officiel et OurAirports), **météo en direct** (vent, visibilité, nuages, température, QNH,
  conditions VFR/IFR, d'après le METAR), **fréquences radio** (tour, sol, ATIS…) et un court
  **résumé Wikipédia** dans la langue choisie.
- Le **logo de la compagnie** s'affiche à côté de l'indicatif, dans la liste et la fiche. `Échap` ou ✕ pour revenir à la liste.
- **⚙** : réglages. Les alertes signalent un avion bas tout près (< 5 km, < 1 500 m), un hélicoptère
  à moins de 8 km, un appareil rare, militaire ou de la liste plane-alert-db à moins de 60 km, une urgence. Elles s'affichent
  en haut du radar (clic : la carte se centre sur l'avion et le suit), et en notification Windows si l'onglet est caché et que vous l'avez autorisé.
- **Urgences dans le monde entier** : toutes les minutes, le relais demande les avions qui affichent
  7700 (détresse), 7600 (panne radio) ou 7500 (détournement), où qu'ils soient. Leur nombre s'affiche
  en rouge (🚨) à côté de « EN DIRECT » (appui : la carte y va et suit l'avion), et une nouvelle urgence
  fait apparaître un bandeau rouge. La fiche explique ce que veut dire le code. Se coupe dans ⚙.
- **★** : appareil de la liste [plane-alert-db](https://github.com/sdr-enthusiasts/plane-alert-db)
  (militaires, police, gouvernements, secours, avions historiques, jets de célébrités…, environ
  17 600 appareils). Sa fiche indique la catégorie et l'exploitant. Le relais télécharge la liste
  (2,5 Mo, depuis GitHub) une fois par semaine et la garde dans `plane-alert-db.csv`.
- Lien direct vers un lieu : `http://localhost:8777/?lat=43.6&lon=3.88&nom=Montpellier`.

Altitudes : sous 6 000 ft, l'altitude barométrique est corrigée avec le QNH (pression locale)
transmis par l'avion, ou celui des avions voisins ; un avion qui atterrit n'affiche donc plus
d'altitude négative par haute pression.

Couleurs : orange < 1 000 m, jaune < 3 000 m, vert < 7 000 m, bleu au-dessus, gris au sol, rouge urgence.

## Comment ça marche

| Fichier | Rôle |
|---|---|
| `index.html` | toute la page : carte, avions, liste, fiche, réglages (enregistrés dans le navigateur) |
| `radar.ps1` | petit relais local : sert la page et va chercher les positions d'avions |
| `Lancer le radar.cmd` | lance `radar.ps1` sans toucher aux réglages de sécurité de Windows |
| `android/` | l'appli Android (même page, relais en Java) et son script de fabrication |

adsb.lol et adsb.fi n'acceptent pas les appels directs depuis une page web, d'où le relais.
Celui-ci n'écoute que sur `localhost` (invisible depuis le réseau) et ne sert que `index.html`. Il
ménage les sources : un relevé gardé 10 s par zone (plusieurs onglets ne multiplient pas les appels),
au plus un appel toutes les 3 s par source, et après un refus « trop de demandes » (429) une pause
de 30 s à 5 min, pendant laquelle il sert le dernier relevé de la zone.
Options : `radar.ps1 -Port 8780 -SansNavigateur`.

Sources, toutes gratuites et sans clé :
- positions : [adsb.lol](https://adsb.lol) (ODbL), [adsb.fi](https://adsb.fi) en secours (usage
  personnel, non commercial) ; un relevé toutes les 15 s ;
- recherche d'un vol : adsb.lol (ou adsb.fi), par le relais, seulement quand vous la lancez ;
- trajets et compagnies : [adsbdb.com](https://www.adsbdb.com), une recherche par vol et par heure ;
- logos des compagnies : `pics.avs.io` (images d'Aviasales), par code de compagnie ;
- photo d'un avion : [planespotters.net](https://www.planespotters.net), par son code hex (ou son
  immatriculation), seulement quand vous ouvrez sa fiche ;
- fond **Contours** : mer, lacs, étangs et frontières, tirés des tuiles vectorielles
  [OpenFreeMap](https://openfreemap.org) (données OpenStreetMap), décodées dans la page ;
- pluie (si ☂ est allumé) : [RainViewer](https://www.rainviewer.com/api.html), gratuit et sans clé,
  directement depuis la page ; images jusqu'au zoom 7, agrandies au-delà ;
- urgences : adsb.lol (ou adsb.fi), par le relais, trois demandes par minute ;
- météo des aéroports : METAR d'[aviationweather.gov](https://aviationweather.gov/data/api/) (NOAA),
  par le relais, gardé 10 minutes, seulement quand une fiche d'aéroport est ouverte ;
- fréquences radio : OurAirports (`airport-frequencies.csv`, 1,3 Mo, lu une fois par session) ;
  résumé : API de Wikipédia (CC BY-SA) ;
- aéroports et pistes : [OurAirports](https://ourairports.com/data/) (domaine public), deux fichiers
  (≈ 17 Mo) lus une fois par lieu ; ce qui est proche (150 km, 470 km pour les grands aéroports) est
  gardé 30 jours dans le navigateur ;
- fonds de carte : tuiles [OpenStreetMap](https://www.openstreetmap.org/copyright) (Sombre, assombri
  dans la page, et Plan), Esri (Gris, Satellite), [OpenTopoMap](https://opentopomap.org) (Relief).
  Usage personnel et modéré uniquement, crédits affichés sous le radar.

## Si ça ne marche pas

- **« Relais injoignable »** : la fenêtre « Radar avions » a été fermée ; relancer `Lancer le radar.cmd`.
- **« Le port 8777 est déjà pris »** : le radar tourne déjà ; le navigateur s'ouvre dessus.
- **La fenêtre se ferme aussitôt** (PC d'entreprise) : l'exécution de scripts PowerShell est peut-être
  bloquée par l'administrateur ; dans ce cas, pas de solution sans son accord.
- **« Too Many Requests » (429)** dans la fenêtre : la connexion a fait trop de demandes (plusieurs
  onglets, autre radar sur le même PC…). Le relais se met en pause tout seul et reprend ; fermer les
  onglets en trop aide.
- **Ouvrir `index.html` directement** (double-clic) ne suffit pas : la page a besoin du relais.

Il existe aussi en version page PhoneBox (écran de bureau sur un vieux téléphone) :
[phonebox-plane-radar](https://github.com/christophe034/phonebox-plane-radar).

## Licence

MIT (voir `LICENSE`). Données : avions © adsb.lol / adsb.fi (ODbL), trajets adsbdb.com, liste plane-alert-db © SDR-Enthusiasts (ODbL), photos © leurs auteurs via planespotters.net, logos pics.avs.io, aéroports OurAirports, cartes © contributeurs OpenStreetMap (dont tuiles OpenFreeMap), Esri, OpenTopoMap.
