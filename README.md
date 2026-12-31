# OpenCode

A Debian amd64 build of [OpenCode](https://github.com/anomalyco/opencode) with the CLI
and embedded web UI in one executable. This fork tracks its own `dev` branch and
publishes independently of the upstream project.

## Install

Download the `.deb` and `SHA256SUMS` from the same [release](https://github.com/Leander-Andersen/opencode/releases).
In a directory containing only those two files, run

```bash
sha256sum --check --ignore-missing SHA256SUMS && sudo apt install ./opencode-leander_*.deb
opencode-leander --version
```

The package installs `/usr/bin/opencode-leander`. It leaves existing per-user
installations and services alone.
This installs a local package. Updates require downloading a newer build.

## Install and update from the terminal

Download the [installer](./install-opencode.sh) once and review it before running it.
Use Bash as a regular user. Public releases require no GitHub account.

```bash
curl -fsSL --proto '=https' https://raw.githubusercontent.com/Leander-Andersen/opencode/dev/install-opencode.sh -o install-opencode.sh
less install-opencode.sh
```

For a per-user installation at `~/.opencode/bin/opencode`, run

```bash
bash install-opencode.sh install --channel pr
~/.opencode/bin/opencode --version
```

For a system package, run `bash install-opencode.sh deb --channel pr`.
This downloads the verified `.deb` and prints the APT command. You can also open
the file in a graphical package installer.

## Channels

| Channel | Source | Published |
| --- | --- | --- |
| `pr` (default) | Tested prereleases from this fork’s `dev` branch | Automatically |
| `beta` | A selected `pr` build | Manually |
| `main` | A selected `beta` build | Manually |

Here `pr` means prerelease. Pull requests never publish builds. A channel stays
empty until its first release. The installer stops if the requested channel is
empty or a checksum fails.

- `bash install-opencode.sh update` updates the per-user binary on its saved channel.
- `bash install-opencode.sh update --channel beta` switches to beta after a successful install.
- `bash install-opencode.sh tag TAG` installs a specific release without changing the saved channel.
- `bash install-opencode.sh rollback` swaps the per-user binary with the previous copy.

Back up your data before testing a new build. Rollback only restores the executable.
Restart any running service yourself. OpenCode’s built-in updater targets upstream.
Set `"update": "disable"` in your global configuration to suppress its automatic checks.

## Builds

A push to `dev` triggers the [Linux build and browser tests](./.github/workflows/fork-debian.yml).
CI [packages the binary](./.github/fork/package-deb.sh), tests it on Debian and
[checks installation, upgrade and rollback](./.github/workflows/fork-install.yml)
before publishing the CLI archive, Debian package and checksums.

To promote a build, open [Verify Debian installer](https://github.com/Leander-Andersen/opencode/actions/workflows/fork-install.yml),
select **Run workflow** on `dev`, choose the destination channel and enter the
version without the tag prefix. For example, `pr-v2.7.0-B.6.g0697c09e9b.L`
takes `2.7.0-B.6.g0697c09e9b.L`. Promotion preserves the exact binaries and their
embedded version. It does not rebuild from the current branch.

[Configuration](https://opencode.ai/docs) · [Contributing](./CONTRIBUTING.md) · [License](./LICENSE)
