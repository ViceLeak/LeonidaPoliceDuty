# Public setup builder

Every stable GitHub release tagged vX.Y.Z with LPD-Release.zip triggers
.github/workflows/public-installer.yml. The workflow verifies the GitHub
asset digest and the internal manifest, builds Windows x64 setup from that
exact package, verifies the embedded payload and attaches
LeonidaPoliceDuty-X.Y.Z-Setup-x64.exe and its SHA-256 checksum. Existing
assets are never overwritten. The release tag and update package are not
changed. The installer remains unsigned unless a separate signing process
is configured.

Manual test from the default branch:
    gh workflow run public-installer.yml --repo ViceLeak/LeonidaPoliceDuty -f tag=v1.4.9 -f verify_only=true

Manual build for a release with a missing installer: omit verify_only.
Publish stable future releases using the maintainer's GitHub CLI credentials,
not a workflow's default GITHUB_TOKEN (which does not trigger a new release
workflow). The repository must allow GitHub Actions and asset uploads.
The package must contain the updated Play.ps1 with support for coroqExe.
COROQ and VISE are prerequisites and are not redistributed. The build is
statically checked on Linux; test a setup on Windows before public use.
