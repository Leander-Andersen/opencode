"""Publish tested Linux artifacts or promote the same bytes to the next channel."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

REPO = "Leander-Andersen/opencode"
CLI = "opencode-linux-x64-baseline.tar.gz"
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+-B\.[0-9]+\.g[0-9a-f]{10}\.L"


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}"]))


def verify(file, expected):
    with file.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if expected != "sha256:" + digest:
        raise ValueError(f"Invalid digest for {file.name}")
    return digest


def from_run(run_id, sha, version):
    run = api(f"actions/runs/{run_id}")
    if not (run["head_sha"] == sha and run["head_branch"] == "dev" and run["event"] == "push"
            and run["head_repository"]["full_name"] == REPO and run["conclusion"] == "success"
            and run["path"] == ".github/workflows/fork-debian.yml"
            and version.endswith(f"-B.{run['run_number']}.g{sha[:10]}.L")):
        raise ValueError("Expected the exact successful dev push and tested version")
    artifacts = api(f"actions/runs/{run_id}/artifacts")["artifacts"]
    for prefix, file in zip(("opencode-linux-x64-", "opencode-leander-deb-"), assets(version)):
        artifact, = [a for a in artifacts if a["name"] == prefix + sha and not a["expired"]]
        archive = Path("artifact.zip")
        with archive.open("wb") as out:
            subprocess.run(["gh", "api", f"repos/{REPO}/actions/artifacts/{artifact['id']}/zip"],
                           stdout=out, stderr=subprocess.DEVNULL, check=True)
        verify(archive, artifact["digest"])
        with zipfile.ZipFile(archive) as bundle:
            # Debian uses ~ for prerelease ordering. Publish URL-safe filenames.
            member = file.name.replace("-B.", "~B.")
            if sorted(bundle.namelist()) != ["SHA256SUMS", member]:
                raise ValueError("Unexpected artifact members")
            with bundle.open(member) as src, file.open("xb") as dst:
                shutil.copyfileobj(src, dst)
            yield verify(file, "sha256:" + bundle.read("SHA256SUMS").decode().split()[0])


def assets(version):
    return [Path(CLI), Path(f"opencode-leander_{version}_amd64.deb")]


def promote(source, version):
    release = api(f"releases/tags/{source}")
    if release["draft"] or not release["prerelease"]:
        raise ValueError("Expected a published prerelease")
    sha = api(f"git/ref/tags/{source}")["object"]["sha"]
    if not version.endswith(f".g{sha[:10]}.L") or sha != release["target_commitish"]:
        raise ValueError("Source tag and release commit disagree")
    digests = []
    for file in assets(version):
        asset, = [a for a in release["assets"] if a["name"] == file.name]
        subprocess.run(["gh", "release", "download", source, "-R", REPO, "-p", file.name], check=True)
        digests.append(verify(file, asset["digest"]))
    return sha, digests


def changes(sha):
    previous = max((r for r in api("releases?per_page=100")
                     if not r["draft"] and re.fullmatch("pr-v" + VERSION, r["tag_name"])
                     and re.fullmatch("[a-f0-9]{40}", r["target_commitish"])),
                    key=lambda r: (r["published_at"], r["id"]), default={}).get("target_commitish")
    if not previous or previous == sha:
        return ""
    comparison = api(f"compare/{previous}...{sha}")
    commits = [c for c in comparison["commits"] if len(c["parents"]) == 1]
    lines = []
    for commit in reversed(commits[-20:]):
        # Release notes are public. Use subjects only, without mentions or Markdown links.
        subject = commit["commit"]["message"].partition("\n")[0][:160]
        subject = re.sub(r"[^\w .,/:()'’+&-]", "", subject).strip()
        if subject:
            lines.append(f"- {subject}")
    if not lines:
        return ""
    if comparison["total_commits"] > len(lines):
        lines.append(f"Full comparison: https://github.com/{REPO}/compare/{previous}...{sha}")
    return "## Changes\n\n" + "\n".join(lines) + "\n\n"


def publish():
    channel = os.environ["CHANNEL"]
    version = os.environ["VERSION"]
    if not re.fullmatch(VERSION, version):
        raise ValueError("Supply the exact build version without a channel prefix")
    if channel == "pr":
        sha = os.environ["BUILD_SHA"]
        digests = list(from_run(int(os.environ["BUILD_RUN"]), sha, version))
        if api("git/ref/heads/dev")["object"]["sha"] != sha:
            raise ValueError("A newer dev push superseded this build")
        summary = changes(sha)
        source = f"https://github.com/{REPO}/actions/runs/{os.environ['BUILD_RUN']}"
    else:
        source = {"beta": "pr", "main": "beta"}[channel] + "-v" + version
        sha, digests = promote(source, version)
        body = api(f"releases/tags/{source}")["body"] or ""
        summary = body.partition("\n\nOpenCode ")[0] + "\n\n" if body.startswith("## Changes") else ""
    files = assets(version)
    checksums = Path("SHA256SUMS")
    checksums.write_text("".join(f"{digest}  {file.name}\n" for digest, file in zip(digests, files)))
    tag = f"{channel}-v{version}"
    notes = (f"{summary}OpenCode {channel} build from {sha}. Source: {source}\n\n"
             "Debian amd64 with the embedded web UI. Download the .deb for the system package "
             "or the tarball for a per-user installation. Verify downloads against SHA256SUMS.\n\n"
             f"Install this channel with `bash install-opencode.sh install --channel {channel}`. "
             f"[Installation guide](https://github.com/{REPO}#readme)")
    flags = ["--latest"] if channel == "main" else ["--prerelease", "--latest=false"]
    subprocess.run(["gh", "release", "create", tag, "-R", REPO, "--target", sha, "--title",
                    f"OpenCode · {channel.upper()} · {version}", "--notes", notes,
                    *flags, *files, checksums], check=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        os.chdir(work)
        publish()
