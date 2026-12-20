# Keeping Lumo up to date

Updates arrive as pull requests:

- **Lumo Desktop:** checked daily by **Update Lumo**.
- **Lumo Code:** checked daily by **Update Lumo Code**.
- **Nix dependencies:** checked weekly by Dependabot.
- **GitHub Actions:** checked weekly by Dependabot.

The bots prepare updates, but **you review and merge them**. Nothing auto-merges.

## Before merging

Check that the build passed. For Lumo releases, see the **Update Lumo** or
**Update Lumo Code** workflow; for a Dependabot update, see **Check**.

After merging, users can update using the commands in the [README](../README.md)
or [system setup guide](advanced.md).

## Local checks

```sh
nix flake check --print-build-logs             # Build and test the native packages
nix flake check --all-systems --no-build      # Evaluate both architectures
nix develop --command bash tests/smoke.sh    # Desktop only, x86_64 Linux
```

The GUI check uses an isolated profile and display. It checks for nonblank content
and prints the screenshot path; it does not sign in. The **Check** workflow runs
native flake checks on both x86_64 and ARM64. Pull requests that only change
`package.nix` or `code.nix` skip **Check**; pushes to `main` still run it.

## Updating Lumo Desktop

```sh
nix shell --inputs-from . nixpkgs#nodejs nixpkgs#minisign --command node scripts/update-lumo.mjs
```

For a newer release, the updater verifies the Debian package and signed filename
with Proton's pinned Minisign key before changing `package.nix`. If verification
fails, check upstream's `src-tauri/tauri.conf.json` and release notes for a key
rotation rather than bypassing verification.

## Updating Lumo Code

The updater verifies Proton's signed release manifest and checks both versioned
Linux archives against it. A changed checksum for the same version fails the check
without rewriting the pins. It only opens a pull request for a newer stable release
after `nix flake check` passes on x86_64 and ARM64. It does not change the Nix lockfile.

To run the same release check locally from the checkout root:

```sh
nix shell --inputs-from . nixpkgs#nodejs --command node scripts/update-lumo-code.mjs
```

A verified newer release updates `code.nix` in your working tree; this command does
not create a commit or PR.

## One-time setup

In **Settings → Actions → General → Workflow permissions**, enable
**Allow GitHub Actions to create and approve pull requests**.

To check immediately, choose **Update Lumo** or **Update Lumo Code** in **Actions**
and select **Run workflow** on `main`.

## Extra branches

Dependabot creates a branch for each update PR. Once its PR is merged, that branch
can be deleted. Enable **Settings → General → Automatically delete head branches**
to have GitHub clean them up for you.
