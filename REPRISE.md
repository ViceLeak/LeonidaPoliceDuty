# Reprise 1.4.7
Consulter README-1.4.7.md pour les changements et l’installation. Les notes de la version 1.4.6 ci-dessous sont conservées comme historique.

# Leonida Police Duty : reprendre le projet

Mod de police **solo** pour GTA VI, BY VICELAGON. Version **1.4.6**, du 26 décembre 2026.
Un seul fichier de code : `mod/LeonidaPoliceDuty.luau` (Luau, environ 484 000 caractères).

Si tu continues avec une IA dans une nouvelle conversation, envoie-lui ce zip et écris :
« Lis REPRISE.md en entier avant de modifier le mod. »

## 1. Règles du projet
- **La fluidité et la qualité du jeu ne se négocient pas.** Aucune recherche permanente, aucune création sans demande du joueur.
- Tout est livré en **commandes PowerShell à coller**, pas en fichier à remplacer à la main.
- Les effets du mod n'existent **qu'en service**. À la fin du service, le joueur retrouve Jason ou Lucia.
- Jouable au clavier et à la souris, et avec toutes les manettes.
- Textes du jeu en français.

## 2. Contenu du zip
| Chemin | Rôle |
|---|---|
| `mod/` | La version actuelle |
| `outils/Installer.ps1` | Copie le mod dans un dossier VISE et relève deux limites de `vise.ini` |
| `outils/Creer-Voix.ps1` | Fabrique les 119 phrases du central (`scripts\lpd_voix`) avec la voix française de Windows |
| `launcher/` | `Launcher.cs` (source du .exe) et `Update.ps1` (bouton Mise à Jour) |
| `tests/tester.py` | Essais du mod hors du jeu |
| `versions/` | Versions 1.3.9, 1.4.3 et 1.4.5, pour revenir en arrière |
| `natives-utilisees.txt` | Fonctions du jeu appelées par le mod, avec leurs signatures |
| `pc/` | Ajouté par la commande PowerShell : dossier du launcher, VISE, voix et réglages du PC d'origine |

## 3. Installer sur un autre PC
1. Installer le jeu et VISE **0.9.0** (https://github.com/letilav0/VISE), version sur laquelle le mod est développé.
2. Dans PowerShell, depuis le dossier `outils` :
   `powershell -ExecutionPolicy Bypass -File .\Installer.ps1`
   `powershell -ExecutionPolicy Bypass -File .\Creer-Voix.ps1`
3. Donner à chaque fois le dossier VISE, celui qui contient `vise.ini`.

Sur le PC d'origine : `%LOCALAPPDATA%\ViceLagon\LeonidaPoliceDuty\`, puis
`Bridge-Test-07\VISE-Runner-Bundle-0.9.0-windows-x64\scripts\` pour le mod et `vise.log` à côté de `scripts` pour le journal.

## 4. Ce que fait le mod
- Prise de service devant 13 commissariats, choix du personnage, équipement, portes et zones accessibles.
- Contrôles à pied et routiers : papiers, alcool, stupéfiants, fouille, menottage animé, escorte, cellules, transport.
- Fichier des véhicules, plaques, numéro de série, véhicules volés, stationnement, lecteur de plaques.
- Dépanneuse à crochet ou à plateau, au choix ou conseillée selon la situation.
- 27 types d'appels avec notification, voix, sous-titres, réponse directe (`Y` / `N`, ou bouton d'action maintenu à la manette).
- Renforts, barrages, grades, procès-verbaux, rapports, réglages.

Touches : `F4` service, `F5` menu, `E` agir (maintenir), `F8` radio, `F3` collègue, `F1` parler, `F2` véhicule.
Manette : croix droite pour agir, croix gauche pour le menu (à maintenir).

## 5. Architecture du fichier
Les sections sont repérées par des titres `-- LPD ...`. Les plus utiles :
- `LPD INPUT 0260` : clavier et manettes (`LPD_pad`).
- `LPD SERVICE 0190`, `STATION ACCESS 0200`, `DOORS 0230` : service, commissariats, portes.
- `LPD CONTROLES A PIED 0260` et `CONTROLE ROUTIER 0300` : contrôles (`road`, `actions`).
- `LPD PUBLIC 0400` : réglages, carrière, appels, table `radio` (textes, voix, notification), menu principal.
- `LPD UNITES 0500` : renforts, transport, cellules, barrages.
- `LPD VOIRIE 0600` : fichier des véhicules, dépanneuse (tables `tow`, `room`, `rig`), icônes, lecteur de plaques.

Tables partagées : `LPD_frame` (état et réglages, `LPD_frame.set`), `LPD_frame.pages` (pages du menu), `LPD_frame.api`.
Pour ajouter une option : la valeur par défaut est en ligne 8 (`set = {...}`) et le choix dans `OPTIONS`.
Pour ajouter un appel : une ligne dans `KINDS`, un texte dans `radio.brief`, la situation dans `radio.scene`,
puis relancer `Creer-Voix.ps1`. Garder la même mise en forme dans `radio.brief` : le script la lit.

## 6. Pièges de VISE 0.9.0 (tous rencontrés)
- **Absents :** `utf8`, `os`, `io`, `debug`, `coroutine`. Un appel provoque `TICK ERROR`.
- **200 variables locales maximum** par bloc : regrouper les fonctions dans des tables.
- **Fichier en ASCII.** Écrire les accents ainsi : `\u{E9}`. Pas d'accents dans les lignes du menu.
- **Jamais de fonction du jeu dans `rows()` ni dans l'affichage** : lire des valeurs déjà enregistrées.
- Une seule boucle : `LPD_register_tick`. Travail lourd 4 fois par seconde au plus.
- Une entité est une chaîne de 16 octets. Les angles sont en radians, l'avant vaut `(-sin h, cos h)`.
- La création d'un personnage ou d'un véhicule cause une saccade de 30 à 200 ms : défaut de VISE, pas du mod.
- Le mod se recharge dès que le fichier est enregistré.
- Taille maximale acceptée par le bouton Mise à Jour : 1 Mo.

## 7. Dépanneuse : ce qu'il ne faut pas refaire
- **Ne jamais attacher le crochet du camion à quoi que ce soit.** Voiture attachée au camion et crochet attaché à la voiture : les deux véhicules s'envolent.
- `_ATTACH_ENTITY_TO_TOW_TRUCK` est refusé par le jeu.
- À crochet : modèle `0x3F0D910B190DB6FC`, pièce `0x1F527E9A`. À plateau : `0xB1AABBE379E6C06B`, pièce `0xE5AD64B7`. Emplacement `0x1C9DD6FE`.
- La voiture remorquée n'a plus de collision : `rig.traffic` retient donc les conducteurs derrière elle.
- La mesure du plateau échoue en jeu, le mod utilise des dimensions estimées (`rig.plan`), et le résultat a été validé.

## 8. Tester
`python tests/tester.py` (il faut le programme `luau`, https://github.com/luau-lang/luau/releases).
- `base` et `complet` doivent toujours passer. `route` échoue parfois par tirage au sort : le script relance.
- Le simulateur **ne reproduit pas la physique** ni l'aspect du jeu : toujours confirmer en jeu.
- Après un essai en jeu, lire `vise.log` : chercher `TICK ERROR`, `LPD 0600`, `LPD 14`.

## 9. État au 26 décembre 2026
**Validé en jeu :** contrôle routier, tests, fouille, menottage, arrestation, dépanneuse à crochet et à plateau, voix du central.

**Pas encore confirmé en jeu :** taser sur un fuyard, transport jusqu'au bout, mise en cellule, stationnement gênant,
appels menés jusqu'au bout pour chaque type, choix de l'icône des commissariats, session de 30 à 45 minutes.

**À faire avant l'alpha publique**
1. Créer un dépôt GitHub public et mettre son nom (`compte/depot`) dans `update.json`, sinon le bouton Mise à Jour ne télécharge rien.
2. Remplacer l'image et le logo officiels de GTA VI dans le launcher : risque vis-à-vis de Rockstar.
3. Mettre le même numéro partout : le launcher affiche « ALPHA 0.5 », le mod « BETA 1.4.6 ».
4. Installateur public final, notice et désinstallation. Fabriquer les voix chez chaque joueur plutôt que de les distribuer.
5. Faire essayer l'installation par une ou deux personnes sur un autre PC.

**Idées pour plus tard :** améliorer la dépanneuse, scènes d'appel plus vivantes (bagarre en cours), écussons sur la carte (VISE les refuse pour l'instant).
