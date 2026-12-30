#!/usr/bin/env bash
# Debian x86-64 (glibc). Run with bash, never source this file.
# To obtain a fresh copy from the fork, run in an empty directory:
#   git clone --depth 1 --branch dev https://github.com/Leander-Andersen/opencode.git
#   cd opencode
#   less install-opencode.sh
# Review the file, then run with bash as your regular user (including from Zsh).
# Requires curl, CA certificates, Python 3, flock, cmp and GNU coreutils.
# For install/update/deb, install gh and run gh auth login once (Actions read access).
#   bash install-opencode.sh bootstrap   # pinned upstream executable with web UI
#   bash install-opencode.sh install     # latest successful dev push in the fork
#   bash install-opencode.sh update      # same selection as install
#   bash install-opencode.sh deb         # download verified .deb here, without installing
# Open the downloaded package with a graphical package installer or use the printed
# apt command. This installs /usr/bin/opencode-leander separately. It does not add
# an APT repository. Repeat deb and apt install to upgrade the system package.
#   bash install-opencode.sh tag TAG     # explicit published fork release
#   bash install-opencode.sh rollback    # swap with the previous local executable
#
# GitHub artifacts expire. Failed downloads never fall back to upstream.
# Digests check transfer integrity. Trust the fork, its workflows and local backup.
# Identical bytes leave both files untouched. Rollback cannot undo data migrations.
# OpenCode's own updater targets upstream. Use this script instead of opencode upgrade.
# Set "update" to "disable" in your global OpenCode config to suppress automatic checks.
# This script leaves configuration and running processes alone.
if [[ ${BASH_SOURCE[0]} != "$0" ]]; then
  echo 'Run with bash, do not source.' >&2
  return 1
fi
set -euo pipefail
umask 077
repo=Leander-Andersen/opencode
die() { printf '%s\n' "$*" >&2; exit 1; }
usage() {
  echo "Usage: bash install-opencode.sh bootstrap | install | update | deb | rollback | tag TAG"
}
dev_sha=
mode=${1:-help}
case "$mode" in
  help|-h|--help) usage; exit 0 ;;
  tag) [[ $# == 2 && $2 =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die 'Provide one release tag.' ;;
  install|update|deb|bootstrap|rollback) [[ $# == 1 ]] || die 'Unexpected arguments.' ;;
  *) usage >&2; exit 2 ;;
esac
[[ $EUID != 0 ]] || die 'Run as the OpenCode user, without sudo.'
[[ $(uname -sm) == 'Linux x86_64' ]] || die 'This installer targets Linux x86-64.'
grep -qx 'ID=debian' /etc/os-release || die 'Debian required.'
[[ ${HOME:-} == /* && -d $HOME ]] || die 'Expected an absolute home directory.'
getconf GNU_LIBC_VERSION >/dev/null || die 'glibc is required.'
for tool in curl python3 flock sha256sum timeout cmp; do
  command -v "$tool" >/dev/null || die "Missing $tool"
done
if [[ $mode == deb ]]; then
  dir=$PWD
else
  dir="$HOME/.opencode/bin"
  bin="$dir/opencode"
  backup="$bin.previous"
  [[ ! -L $HOME/.opencode && ! -L $dir ]] || die 'Refusing symlinked installation directory.'
  mkdir -p "$dir"
  exec 9<"$dir"
  flock -n 9 || die 'Another installation is running.'
  for f in "$bin" "$backup"; do
    [[ ! -L $f && ( ! -e $f || -f $f ) ]] || die "Refusing to replace $f"
  done
fi
tmp=$(mktemp -d "$dir/.install.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
get() {
  curl -q --proto '=https' --proto-redir '=https' -fsSL --connect-timeout 15 \
    --retry 3 --max-time 600 "$1" -o "$2"
}
# Resolve a single successful push, then use only that run's immutable artifact ID.
download_dev() {
  command -v gh >/dev/null || die 'Install the GitHub CLI (gh) and run gh auth login for github.com.'
  python3 -I - "$repo" "$tmp" "$mode" <<'PY'
import hashlib, json, pathlib, re, shutil, subprocess, sys, zipfile

repo, directory, mode = sys.argv[1:]
root = pathlib.Path(directory)
asset = "opencode-linux-x64-baseline.tar.gz"

def api(path, output=None):
    # A failed redirect can include a signed download URL in gh's error text.
    result = subprocess.run(
        ["gh", "api", "--hostname", "github.com", f"repos/{repo}/actions/{path}"],
        stdout=output or subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=600,
    )
    if result.returncode:
        sys.exit("GitHub Actions download failed. Check gh auth status, Actions read access and network connectivity.")
    if output is None:
        return json.loads(result.stdout)

runs = api("workflows/fork-debian.yml/runs?branch=dev&event=push&status=success&per_page=1")["workflow_runs"]
if not runs:
    sys.exit("No successful dev push build. No upstream fallback.")
run = runs[0]
sha = run["head_sha"]
if not (run["repository"]["full_name"] == run["head_repository"]["full_name"] == repo
        and run["head_branch"] == "dev" and run["path"] == ".github/workflows/fork-debian.yml"
        and run["event"] == "push" and run["status"] == "completed" and run["conclusion"] == "success"
        and re.fullmatch("[0-9a-f]{40}", sha) and type(run["id"]) is int):
    sys.exit("Unexpected dev workflow metadata")
print(f"Using {repo} dev {sha} (run {run['id']})", flush=True)
artifacts = api(f"runs/{run['id']}/artifacts")["artifacts"]
prefix = "opencode-leander-deb-" if mode == "deb" else "opencode-linux-x64-"
matches = [a for a in artifacts if a["name"] == prefix + sha]
if len(matches) != 1 or matches[0]["expired"] is not False:
    sys.exit("Dev artifact missing or expired. Re-run the dev push build on GitHub.")
artifact = matches[0]
source = artifact["workflow_run"]
if (source["id"] != run["id"] or source["head_sha"] != sha or source["head_branch"] != "dev"
        or type(artifact["id"]) is not int or not re.fullmatch("sha256:[0-9a-f]{64}", artifact.get("digest") or "")):
    sys.exit("Invalid artifact metadata or missing GitHub SHA-256")
archive = root / "artifact.zip"
with archive.open("wb") as out:
    api(f"artifacts/{artifact['id']}/zip", out)
digest = hashlib.sha256()
with archive.open("rb") as stream:
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(chunk)
if "sha256:" + digest.hexdigest() != artifact["digest"]:
    sys.exit("GitHub artifact SHA-256 mismatch")
with zipfile.ZipFile(archive) as bundle:
    if mode == "deb":
        pattern = r"opencode-leander_[0-9]+\.[0-9]+\.[0-9]+~B\.[0-9]+\.g" + sha[:10] + r"\.L_amd64\.deb"
        asset = next((name for name in bundle.namelist() if re.fullmatch(pattern, name)), "")
        if not asset:
            sys.exit("Missing Debian package for selected commit")
    if sorted(bundle.namelist()) != ["SHA256SUMS", asset] or bundle.getinfo("SHA256SUMS").file_size > 256:
        sys.exit("Unexpected artifact contents")
    checksum = bundle.read("SHA256SUMS").decode("ascii")
    if not re.fullmatch(r"[0-9a-f]{64}  " + re.escape(asset) + r"\n?", checksum):
        sys.exit("Invalid archive checksum file")
    with bundle.open(asset) as src, (root / "download").open("wb") as dst:
        shutil.copyfileobj(src, dst)
(root / "meta").write_text(f"{sha} {asset} {checksum[:64]}\n")
PY
}

if [[ $mode == rollback ]]; then
  [[ -f $backup ]] || die 'No previous binary available.'
  cp "$backup" "$tmp/candidate"
else
  if [[ $mode == install || $mode == update || $mode == deb ]]; then
    download_dev
    read -r dev_sha asset digest < "$tmp/meta"
  elif [[ $mode == bootstrap ]]; then
    repo=anomalyco/opencode
    tag=v2.7.0
    asset=opencode-linux-x64-baseline.tar.gz
    digest=da3079ad0a80fa2c4c751ac5a14e1d6f7877f2529cbc417a039fe563e7171c60
  else
    selector="tags/$2"
    get "https://api.github.com/repos/$repo/releases/$selector" "$tmp/release.json" ||
      die "Cannot fetch $repo release $selector. No upstream fallback. Use bootstrap for upstream v2.7.0."
    python3 -I - "$tmp/release.json" "${2:-}" > "$tmp/meta" <<'PY'
import json, re, sys
with open(sys.argv[1]) as f:
    release = json.load(f)
tag = release["tag_name"]
if release["draft"] is not False or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", tag):
    sys.exit("Draft or unsupported tag")
if sys.argv[2] and tag != sys.argv[2]:
    sys.exit("Release tag mismatch")
assets = {a["name"]: a for a in release["assets"] if a["state"] == "uploaded"}
for name in ("opencode-linux-x64-baseline.tar.gz", "opencode-linux-x64.tar.gz", "opencode-linux-x64"):
    if name in assets:
        digest = assets[name].get("digest") or ""
        if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
            sys.exit("No valid GitHub SHA-256 digest for " + name)
        print(tag, name, digest[7:])
        break
else:
    sys.exit("No compatible Linux x64 release asset. Source archives are not executables.")
PY
    read -r tag asset digest < "$tmp/meta"
  fi
  if [[ $mode == bootstrap || $mode == tag ]]; then
    echo "Downloading $repo $tag • $asset"
    get "https://github.com/$repo/releases/download/$tag/$asset" "$tmp/download"
  fi
  (cd "$tmp" && printf '%s  download\n' "$digest" | sha256sum --check --status) ||
    die 'SHA-256 mismatch. Current binary unchanged.'
  if [[ $mode == deb ]]; then
    # Link only after verification. Never replace an unrelated local file.
    if [[ -e $asset || -L $asset ]]; then
      if [[ ! -f $asset || -L $asset ]] || ! cmp -s "$tmp/download" "$asset"; then
        die "Refusing to overwrite $asset"
      fi
    else
      ln -T "$tmp/download" "$asset"
    fi
    echo "Verified $asset. To install or upgrade /usr/bin/opencode-leander:"
    echo "sudo apt install ./$asset"
    exit 0
  fi
  if [[ $asset == *.tar.gz ]]; then
    # Never extract archive paths or links into the installation directory.
    python3 -I - "$tmp/download" > "$tmp/candidate" <<'PY'
import shutil, sys, tarfile
with tarfile.open(sys.argv[1], "r:gz") as archive:
    item = archive.next()
    if not item or item.name != "opencode" or not item.isfile():
        sys.exit("Expected a regular opencode executable")
    with archive.extractfile(item) as source:
        shutil.copyfileobj(source, sys.stdout.buffer)
    if archive.next():
        sys.exit("Unexpected extra archive member")
PY
  else
    mv "$tmp/download" "$tmp/candidate"
  fi
fi

# Also check local rollback candidates before running them.
python3 -I - "$tmp/candidate" <<'PY'
import sys
with open(sys.argv[1], "rb") as f:
    header = f.read(64)
if header[:6] != b"\x7fELF\x02\x01" or header[18:20] != b"\x3e\x00":
    sys.exit("Expected a Linux x86-64 executable")
PY
chmod 755 "$tmp/candidate"
mkdir "$tmp/home"
version=$(cd "$tmp/home" && env -i HOME="$tmp/home" PATH=/usr/bin:/bin OPENCODE_DISABLE_AUTOUPDATE=1 \
  timeout -k 5 30 "$tmp/candidate" --version 9<&-)
[[ $version =~ ^opencode\ v[0-9]+\.[0-9]+\.[0-9]+([+-][a-zA-Z0-9.+-]+)?$ ]] || die 'Unexpected version response.'
if [[ $mode == bootstrap && $version != 'opencode v2.7.0' ]]; then die 'Unexpected bootstrap version.'; fi
# Accept the first unbranded dev build while its successor is building.
if [[ -n $dev_sha && $version != *"-B."*".g${dev_sha:0:10}.L" && $version != *"-dev.${dev_sha:0:10}" ]]; then
  die 'Binary does not match the selected dev commit.'
fi
echo "$version"
if [[ -f $bin ]]; then
  if cmp -s "$bin" "$tmp/candidate"; then
    echo "Identical binary already installed."
    exit 0
  elif [[ $? != 1 ]]; then
    die 'Cannot compare binaries.'
  fi
  cp -p "$bin" "$tmp/previous"
  mv -Tf "$tmp/previous" "$backup"
fi
mv -Tf "$tmp/candidate" "$bin"
echo "Installed $bin. Existing processes keep running until you restart them."
echo 'No configuration or service changes. Rollback only restores the executable.'
