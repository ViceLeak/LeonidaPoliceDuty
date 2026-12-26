# Leonida Police Duty 1.4.7 — Dispatch & remise des suspects
By ViceLagon · COROQ / VISE 0.9.0 · version de test.

## Installation
Fermer jeu et launcher. Extraire cette archive, ouvrir PowerShell dans son dossier racine, lancer :
`powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\outils\Installer-1.4.7.ps1`
Si Windows bloque un fichier, inspecter puis utiliser Unblock-File sur les scripts concernés.
Cette commande conserve les sauvegardes, voix, paramètres du jeu et données VISE.
Le launcher graphique Launcher.ps1 n'était pas inclus dans le ZIP 1.4.6 : l'installateur identifie son gestionnaire de clic par AST. Il demande le numéro si ambigu. Si aucun ne correspond, laisser intact et utiliser LauncherSettings.ps1 directement. La routine de lancement automatique est ajoutée au Launcher.ps1 existant. L'EXE existant appelle ce fichier sans recompilation.

## Commissariats / points
Sources communautaires : https://www.lcpdfr.com/vi-bolo/locations/ et https://gtaplaybook.com/gta6/answers/police-stations/
- Hamlet (id 5, Palmetto Ave) : véritable cellule documentée.
- Vice City / Tequesta (id 6) : hall d'accueil, aucune cellule documentée ; remise parking.
- Vice Dale (id 8) : sous-sol, garage, armurerie, pas de cellule confirmée ; remise parking.
- LHP (13) : garage et vestiaires, parking.
- Key Lento (1), Watson Bay (3), Mariana Sheriff (4), Vice Beach (7), Capri (9), Port Gellhorn (10), Ambrosia (11) : extérieur documenté.
- Southwind (2), Leonard County (12) : accès aux cellules non confirmé. La position actuelle de l'id 12 correspond à Waning Sands dans la base communautaire ; ne pas déplacer automatiquement le repère historique.
- Les X/Y de six fourrières sont des repères communautaires (id 1,6,8,10,12,13) ; le Z est approximatif, jamais utilisé pour autoriser une remise. Pour les autres, le GPS dirige vers le repère du commissariat actuel.
- Au poste, en service et à pied : F5 > Unites > Cellules > Placer la cellule ici (Hamlet) ou Placer le point parking ici (ailleurs). Choisir un endroit réel, libre, à moins de 150 m du repère du poste. Le point exact XYZ est enregistré sous handoff_147 et marqué sur la carte en service. Les petits repères non calibrés servent seulement à s’orienter et ne permettent pas de déposer un suspect. Les données cellules_0500 restent intactes ; la cellule Hamlet existante est reprise si présente.
- Escorter le suspect arrêté et menotté jusqu'au point ; joueur à 6 m, suspect à 4 m. Choisir la remise. Le parking simule une passation à la garde, sans PNJ supplémentaire ; ce n'est pas une vraie IA de garde. Les détenus sont libérés du contrôle du mod quand on s'éloigne ou termine le service.

## Central
Les appels automatiques existants restent activables par fréquence dans les réglages (normale par défaut). Le délai est inchangé. Un appel accepté est exclusif ; après traitement, perte du suspect ou abandon, état bilan. F5 > Appels > Confirmer la fin d'intervention. Aucun nouvel appel automatique ni manuel tant que le bilan n'est pas confirmé ou que le joueur a un contrôle, un détenu ou une dépanneuse active. Fin de service annule l'appel sans créditer automatiquement les points. Les appels refusés ou non acceptés expirent normalement. Les points d'appel sont crédités à la confirmation ; les autres récompenses continuent comme avant.

## GitHub
Le compte n'est pas connecté dans l'environnement de développement ; le dépôt distant n'est pas encore créé. Dans Windows : installer Git et GitHub CLI, puis `gh auth login --hostname github.com --web`, et lancer `powershell.exe -NoProfile -File .\outils\Publier-GitHub.ps1`. Le script affiche le compte et requiert PUBLIER pour créer le dépôt public sous ce compte, pousser uniquement les sources listées et publier la release. Vérifier les droits de publication du code avant de confirmer. La release contient le mod .luau et GitHub fournit son digest SHA-256. Aucune donnée personnelle ni fichier du jeu n'est publié. Le script configure update.json. Pour les prochaines versions augmenter le numéro dans le mod puis relancer.
La roue crantée permet de choisir le dépôt public et d'activer l'installation automatique au démarrage (le mod uniquement, pas le launcher lui-même). Le bouton mise à jour conserve aussi l'installation locale si aucun dépôt n'est renseigné. La vérification distante contrôle la version, le SHA-256, l'URL, et ne rétrograde pas automatiquement. Le jeu doit être fermé.

## Tests
Contrôles statiques : fichier ASCII sous 1 Mio, aucune nouvelle signature native par rapport à 1.4.6, ancres des modifications vérifiées. Harnais de simulation adapté à la nouvelle confirmation. Luau et PowerShell Windows non disponibles dans l'environnement courant : tests de simulation, syntaxe Windows et test en jeu à effectuer. Le dépôt distant et le vrai gestionnaire de la roue n'ont pas été vérifiés. Ne pas publier avant un test en jeu.
