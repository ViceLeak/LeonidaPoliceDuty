# Leonida Police Duty 1.4.11 - Complete updates

The full release contains the launcher scripts and the Luau mod. The existing EXE wrapper, background, watcher and VISE installation remain in place. Local update.json, saved game paths, logs, saves, profiles and game files are never included.

At startup the launcher verifies the GitHub asset SHA-256, version, manifest and script syntax, backs up changed files, then installs the full package. The launcher restarts if needed. No automatic downgrade.

For later releases, edit the intended sources in launcher/ and mod/, update the Luau version marker, then run outils/Publier-Release.ps1 -Version X.Y.Z from the maintainer's authenticated Windows PC. This publisher does not install locally. Do not edit or republish existing release tags.

COROQ 1.5.1: passing a selected executable to Coroq.exe uses its native library import and launch path. Existing installations are reused by COROQ; a new game installation may need its own preparation or hook settings.