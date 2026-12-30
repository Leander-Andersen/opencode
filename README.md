# OpenCode · Leander beta

**[Download the Debian build](https://github.com/Leander-Andersen/opencode/actions/workflows/fork-debian.yml?query=branch%3Adev+event%3Apush+is%3Asuccess)** · [Installer](./install-opencode.sh) · [Installer tests](https://github.com/Leander-Andersen/opencode/actions/workflows/fork-install.yml)

This independent fork of [OpenCode](https://github.com/anomalyco/opencode) builds the AI coding CLI and embedded web UI for **Debian amd64 (x86-64, glibc)**. Leander beta builds come from this repository’s `dev` branch. The upstream OpenCode team does not publish or support these builds.

## Install the Debian package

Sign in to GitHub, open the [successful dev builds](https://github.com/Leander-Andersen/opencode/actions/workflows/fork-debian.yml?query=branch%3Adev+event%3Apush+is%3Asuccess), and select the newest successful **push**. Under **Artifacts**, download **`opencode-leander-deb-…`**. Extract the ZIP into an empty folder. In that folder, run

```bash
sha256sum -c SHA256SUMS && sudo apt install ./opencode-leander_*.deb
opencode-leander --version
```

You can also open the verified `.deb` in a graphical package installer. Repeat with a newer package to upgrade. This installs `/usr/bin/opencode-leander` without adding an APT repository. An existing service that runs `~/.opencode/bin/opencode` will keep using that file.

## Get the latest build from the terminal

Run these commands as your regular user. Install the [GitHub CLI](https://cli.github.com/) and sign in with `gh auth login` if needed. GitHub requires authentication to download Actions artifacts. The installer also needs Bash, curl, CA certificates, Python 3, flock, cmp and GNU coreutils.

```bash
curl -fsSL --proto '=https' https://raw.githubusercontent.com/Leander-Andersen/opencode/dev/install-opencode.sh -o install-opencode.sh
less install-opencode.sh
```

Choose one installation method. Run the script with Bash even if your login shell is Zsh.

| Goal | Command |
| --- | --- |
| Download the verified system package and print its APT command | `bash install-opencode.sh deb` |
| Install the fork at `~/.opencode/bin/opencode` | `bash install-opencode.sh install` |
| Update that per-user binary | `bash install-opencode.sh update` |
| Restore the previous per-user binary | `bash install-opencode.sh rollback` |

The script checks GitHub’s artifact digest and the enclosed SHA-256 checksum. Identical installs leave the binary and backup alone. Restart any running service yourself. Rollback only swaps the executable. Back up your data before trying a beta.

**Use the same method for updates.** OpenCode’s built-in updater targets upstream. To suppress automatic checks, set `"update": "disable"` in your global OpenCode configuration. The installer’s `bootstrap` command explicitly installs upstream v2.7.0.

## How builds work

Each push to `dev` runs the [build and browser tests](./.github/workflows/fork-debian.yml). The [package script](./.github/fork/package-deb.sh) produces the Debian package. CI installs and removes it in a clean Debian container, then uploads the package and CLI as separate Actions artifacts for 90 days. A [follow-up job](./.github/workflows/fork-install.yml) tests the installer, upgrade and rollback.

In `2.7.0-B.3.g6eee3fc54d.L`, **B** means beta, **3** is the build number, **g6eee3fc54d** identifies the source commit and **L** means Leander.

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
