# OpenCode · Leander

**[Download from Releases](https://github.com/Leander-Andersen/opencode/releases)** · [Installer](./install-opencode.sh) · [Builds](https://github.com/Leander-Andersen/opencode/actions/workflows/fork-debian.yml) · [Installer checks and publishing](https://github.com/Leander-Andersen/opencode/actions/workflows/fork-install.yml)

This independent fork of [OpenCode](https://github.com/anomalyco/opencode) packages the CLI and embedded web UI for **Debian amd64 (x86-64, glibc)**. The upstream OpenCode team does not publish or support these builds.

## Choose a channel

| Channel | What you get | Publication |
| --- | --- | --- |
| **`pr`** (default) | The latest published prerelease from this fork’s `dev` branch | Automatic after build, browser, packaging and installer checks pass |
| `beta` | A selected `pr` build | Manual promotion to a beta prerelease |
| `main` | A selected `beta` build | Manual promotion to a regular release |

Here `pr` means **prerelease**. Pull requests and feature branches cannot publish. Empty channels report an error and leave your installation alone. Promotion copies the verified assets unchanged, so the embedded build version stays the same. In `2.7.0-B.4.g058faf0d9b.L`, **B** marks a development build, **4** is the build number, **g058faf0d9b** identifies the commit, and **L** means Leander.

## Install or update

Use your regular account. Public releases need no GitHub login. The installer requires Bash, curl, CA certificates, Python 3, flock, cmp and GNU coreutils. Download and review it in a clean directory, then run it with Bash even if you use Zsh.

```bash
curl -fsSL --proto '=https' https://raw.githubusercontent.com/Leander-Andersen/opencode/dev/install-opencode.sh -o install-opencode.sh
less install-opencode.sh
```

### Per-user executable

```bash
bash install-opencode.sh install --channel pr
~/.opencode/bin/opencode --version
```

- Update on the saved channel with `bash install-opencode.sh update`.
- Switch channels with `bash install-opencode.sh update --channel beta` or `bash install-opencode.sh update --channel main` once those channels have builds.
- Restore the previous executable with `bash install-opencode.sh rollback`. Rollback does not undo data migrations or change your channel.
- Pin a specific release by passing its full tag to `bash install-opencode.sh tag TAG`.

The installer verifies GitHub’s SHA-256 digest before executing the binary. It refuses symlinked launchers and preserves the backup on identical installs. Restart any running service yourself. Use this script for fork updates. OpenCode’s built-in updater targets upstream. To suppress its automatic checks, set `"update": "disable"` in your global OpenCode configuration.

### Debian system package

Run `bash install-opencode.sh deb --channel pr` to download the verified package and print the exact APT command. Open the file with a graphical package installer or use that command. Repeat with the desired channel for upgrades.

Alternatively, download the `.deb` and `SHA256SUMS` from the same [release](https://github.com/Leander-Andersen/opencode/releases) into an empty folder and run

```bash
sha256sum -c --ignore-missing SHA256SUMS && sudo apt install ./opencode-leander_*.deb
opencode-leander --version
```

The package installs `/usr/bin/opencode-leander` without adding an APT repository. A service using `~/.opencode/bin/opencode` continues using that file.

## Publishing

A successful [dev build](./.github/workflows/fork-debian.yml) produces the [Debian package](./.github/fork/package-deb.sh) and CLI archive. The [installer workflow](./.github/workflows/fork-install.yml) tests the Actions artifacts as a regular Debian user before publishing a `pr-v…` tag with both files and checksums. Only this pre-publication test needs the authenticated `--channel actions` option. The separate `bootstrap` command explicitly installs upstream v2.7.0.

To promote a build, a maintainer runs **Actions → Verify Debian installer → Run workflow** on `dev`, selects the destination channel and enters the exact version without the channel prefix. For example, a tag of `pr-v2.7.0-B.4.g058faf0d9b.L` takes the input `2.7.0-B.4.g058faf0d9b.L`. Promotion to `main` requires the corresponding `beta` release.

## Agents

OpenCode includes two built-in agents you can switch between with the `Tab` key.

- **build** - Default, full-access agent for development work
- **plan** - Read-only agent for analysis and code exploration
  - Denies file edits by default
  - Asks permission before running bash commands
  - Ideal for exploring unfamiliar codebases or planning changes

Also included is a **general** subagent for complex searches and multistep tasks.
This is used internally and can be invoked using `@general` in messages.

Learn more about [agents](https://opencode.ai/docs/agents).

## Project resources

- [Upstream configuration documentation](https://opencode.ai/docs)
- [Contributing guidelines](./CONTRIBUTING.md)
- [MIT license](./LICENSE)
