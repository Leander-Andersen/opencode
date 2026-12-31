#!/usr/bin/env bash
# Debian x86-64 (glibc). Run with bash, never source this file.
# To obtain a fresh copy from the fork, run in an empty directory:
#   git clone --depth 1 --branch dev https://github.com/Leander-Andersen/opencode.git
#   cd opencode
#   less install-opencode.sh
# Review the file, then run with bash as your regular user (including from Zsh).
# Requires curl, CA certificates, Python 3, flock, cmp and GNU coreutils.
# Public releases need no GitHub login. pr follows tested dev prereleases.
# beta and main require separately promoted releases. Empty channels fail closed.
#   bash install-opencode.sh install                 # default pr
#   bash install-opencode.sh update                  # last successful per-user channel
#   bash install-opencode.sh update --channel beta   # switch to beta
#   bash install-opencode.sh deb --channel main      # download a .deb only (default pr)
#   bash install-opencode.sh bootstrap               # pinned upstream v2.7.0
# Open the downloaded package with a graphical package installer or use the printed
# apt command. This installs /usr/bin/opencode-leander separately. It does not add
# an APT repository. Repeat deb and apt install to upgrade the system package.
#   bash install-opencode.sh tag TAG     # explicit published fork release
#   bash install-opencode.sh rollback    # swap with the previous local executable
#
# Only --channel actions uses expiring dev artifacts and needs authenticated gh.
# actions, tag, bootstrap, deb and rollback leave the per-user channel unchanged.
# Failed downloads never fall back to another channel or upstream.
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
  echo "Usage: bash install-opencode.sh {install|update|deb} [--channel pr|beta|main|actions]"
  echo "       bash install-opencode.sh bootstrap | rollback | tag TAG"
}
dev_sha=
channel=
expected_version=
pinned_tag=
mode=${1:-help}
case "$mode" in
  help|-h|--help) usage; exit 0 ;;
  tag)
    [[ $# == 2 && $2 =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die 'Provide one release tag.'
    pinned_tag=$2
    ;;
  install|update|deb)
    if [[ $# != 1 ]]; then
      [[ $# == 3 && $2 == --channel && $3 =~ ^(pr|beta|main|actions)$ ]] ||
        die 'Expected --channel pr, beta, main or actions.'
      channel=$3
    fi
    ;;
  bootstrap|rollback) [[ $# == 1 ]] || die 'Unexpected arguments.' ;;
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
  channel_file="$dir/.opencode-channel"
  for f in "$bin" "$backup" "$channel_file"; do
    [[ ! -L $f && ( ! -e $f || -f $f ) ]] || die "Refusing to replace $f"
  done
  if [[ $mode == update && -z $channel && -f $channel_file ]]; then
    channel=$(<"$channel_file")
    [[ $channel =~ ^(pr|beta|main)$ ]] || die 'Invalid saved channel. Specify --channel explicitly.'
  fi
fi
if [[ $mode == install || $mode == update || $mode == deb ]]; then
  channel=${channel:-pr}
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

# The latest-release endpoint omits prereleases. Compare publication timestamps
# explicitly because GitHub can list build 9 ahead of build 10.
resolve_release() {
  local page=1 selector
  while :; do
    selector="?per_page=100&page=$page"
    if [[ -n $pinned_tag ]]; then selector="/tags/$pinned_tag"; fi
    get "https://api.github.com/repos/$repo/releases$selector" "$tmp/release.json" ||
      die "Cannot fetch $repo release metadata. No fallback."
    python3 -I - "$tmp/release.json" "$channel" "$mode" "$pinned_tag" > "$tmp/meta" <<'PY'
import json, re, sys

path, channel, mode, pinned = sys.argv[1:]
with open(path) as f:
    data = json.load(f)
if pinned:
    release = data
    if release["tag_name"] != pinned or release["draft"] is not False:
        sys.exit("Draft or mismatched release tag")
else:
    if not isinstance(data, list):
        sys.exit("Invalid GitHub release list")
    release = max((r for r in data if r["draft"] is False
                   and r["tag_name"].startswith(channel + "-v")),
                  key=lambda r: (r["published_at"], r["id"]), default=None)
    if release is None:
        if len(data) == 100:
            sys.exit(0)  # Empty metadata signals the next page.
        sys.exit(f"No published {channel} release. No fallback.")

tag = release["tag_name"]
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", tag):
    sys.exit("Unsupported release tag")
if tag.startswith(("pr-v", "beta-v", "main-v")):
    track, version = tag.split("-v", 1)
    if release["prerelease"] is not (track != "main"):
        sys.exit("Release type does not match channel")
    sha = release.get("target_commitish", "")
    if not (re.fullmatch(r"[0-9a-f]{40}", sha) and
            re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+-B\.[0-9]+\.g" + sha[:10] + r"\.L", version)):
        sys.exit("Release version does not match the source commit")
if mode == "deb":
    version = tag.split("-v", 1)[1]
    names = [f"opencode-leander_{version}_amd64.deb"]
elif pinned:
    names = ["opencode-linux-x64-baseline.tar.gz", "opencode-linux-x64.tar.gz", "opencode-linux-x64"]
else:
    names = ["opencode-linux-x64-baseline.tar.gz"]

for name in names:
    assets = [a for a in release["assets"] if a["name"] == name]
    if not assets:
        continue
    if len(assets) != 1 or assets[0]["state"] != "uploaded":
        sys.exit("Incomplete or ambiguous release asset")
    digest = assets[0].get("digest") or ""
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
        sys.exit("Missing GitHub SHA-256 for " + name)
    print(tag, name, digest[7:])
    break
else:
    sys.exit("No matching Linux x64 asset for " + tag)
PY
    if [[ -s $tmp/meta ]]; then break; fi
    ((page += 1))
  done
  read -r tag asset digest < "$tmp/meta"
}

remember_channel() {
  case "$channel" in
    pr|beta|main)
      printf '%s\n' "$channel" > "$tmp/channel"
      mv -Tf "$tmp/channel" "$channel_file"
      ;;
  esac
}

if [[ $mode == rollback ]]; then
  [[ -f $backup ]] || die 'No previous binary available.'
  cp "$backup" "$tmp/candidate"
else
  if [[ $channel == actions ]]; then
    download_dev
    read -r dev_sha asset digest < "$tmp/meta"
  else
    if [[ $mode == bootstrap ]]; then
      repo=anomalyco/opencode
      tag=v2.7.0
      asset=opencode-linux-x64-baseline.tar.gz
      digest=da3079ad0a80fa2c4c751ac5a14e1d6f7877f2529cbc417a039fe563e7171c60
      expected_version=$tag
    else
      resolve_release
      if [[ $tag =~ ^(pr|beta|main)-(v.+)$ ]]; then expected_version=${BASH_REMATCH[2]}; fi
    fi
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
if [[ -n $expected_version && $version != "opencode $expected_version" ]]; then
  die 'Binary version does not match the release tag.'
fi
# Accept the first unbranded dev build while its successor is building.
if [[ -n $dev_sha && $version != *"-B."*".g${dev_sha:0:10}.L" && $version != *"-dev.${dev_sha:0:10}" ]]; then
  die 'Binary does not match the selected dev commit.'
fi
echo "$version"
if [[ -f $bin ]]; then
  if cmp -s "$bin" "$tmp/candidate"; then
    remember_channel
    echo "Identical binary already installed."
    exit 0
  elif [[ $? != 1 ]]; then
    die 'Cannot compare binaries.'
  fi
  cp -p "$bin" "$tmp/previous"
  mv -Tf "$tmp/previous" "$backup"
fi
mv -Tf "$tmp/candidate" "$bin"
remember_channel
echo "Installed $bin. Existing processes keep running until you restart them."
echo 'No configuration or service changes. Rollback only restores the executable.'
