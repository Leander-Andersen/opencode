import { Option, Schema } from "effect"
import { execFile } from "node:child_process"
import { lstatSync, statSync } from "node:fs"
import { mkdtemp, rm, writeFile } from "node:fs/promises"
import { homedir, tmpdir } from "node:os"
import path from "node:path"
import { promisify } from "node:util"
import installer from "../../../../install-opencode.sh" with { type: "text" }

const catalog = Schema.decodeUnknownOption(
  Schema.Array(
    Schema.Struct({
      tag_name: Schema.String,
      target_commitish: Schema.String,
      draft: Schema.Boolean,
      prerelease: Schema.Boolean,
      body: Schema.NullOr(Schema.String),
      published_at: Schema.NullOr(Schema.String),
      assets: Schema.Array(
        Schema.Struct({
          name: Schema.String,
          state: Schema.String,
          digest: Schema.optional(Schema.NullOr(Schema.String)),
        }),
      ),
    }),
  ),
)
const pattern = /^(pr|beta|main)-v(\d+\.\d+\.\d+-B\.\d+\.g([0-9a-f]{10})\.L)$/
const execute = promisify(execFile)

// Refuse to overwrite another installation or replace an update that is waiting for a restart.
export function supported(): boolean {
  if (process.platform !== "linux" || process.arch !== "x64" || process.getuid?.() === 0) return false
  const bin = path.join(homedir(), ".opencode", "bin", "opencode")
  if (process.execPath !== bin) return false
  const disk = lstatSync(bin, { throwIfNoEntry: false })
  const running = statSync("/proc/self/exe", { throwIfNoEntry: false })
  return !!disk?.isFile() && !!running && disk.dev === running.dev && disk.ino === running.ino
}

export async function releases() {
  const response = await fetch("https://api.github.com/repos/Leander-Andersen/opencode/releases?per_page=100", {
    headers: { Accept: "application/vnd.github+json", "User-Agent": "opencode-fork-updater" },
    redirect: "error",
    signal: AbortSignal.timeout(15_000),
  })
  if (!response.ok) throw new Error(`GitHub release lookup failed (HTTP ${response.status}).`)
  const result = catalog(await response.json())
  if (Option.isNone(result)) throw new Error("Unexpected GitHub release data.")
  return result.value
    .toSorted((a, b) => (b.published_at ?? "").localeCompare(a.published_at ?? ""))
    .flatMap((release) => {
      const tag = release.tag_name
      const match = pattern.exec(tag)
      if (!match || release.draft || !release.published_at || release.prerelease !== (match[1] !== "main")) return []
      if (!/^[a-f0-9]{40}$/.test(release.target_commitish) || !release.target_commitish.startsWith(match[3])) return []
      const assets = release.assets.filter((asset) => asset.name === "opencode-linux-x64-baseline.tar.gz")
      if (
        assets.length !== 1 ||
        assets[0].state !== "uploaded" ||
        !/^sha256:[a-f0-9]{64}$/.test(assets[0].digest ?? "")
      )
        return []
      return [
        { tag, version: match[2], notes: release.body?.trim().slice(0, 8192) ?? "", published: release.published_at },
      ]
    })
}

export async function install(tag: string): Promise<void> {
  if (!supported()) throw new Error("The running executable must match the per-user OpenCode installation.")
  if (!pattern.test(tag) || !(await releases()).some((release) => release.tag === tag))
    throw new Error("Select an available OpenCode release.")

  // The same pinned-tag installer used from the terminal verifies SHA-256 and --version,
  // locks the target directory, and preserves the previous binary before the atomic swap.
  const work = await mkdtemp(path.join(tmpdir(), "opencode-update-"))
  try {
    const file = path.join(work, "install-opencode.sh")
    await writeFile(file, installer, { mode: 0o600, flag: "wx" })
    await execute("/bin/bash", [file, "tag", tag], {
      cwd: work,
      env: {
        HOME: homedir(),
        PATH: "/usr/bin:/bin",
        HTTPS_PROXY: process.env.https_proxy ?? process.env.HTTPS_PROXY,
        NO_PROXY: process.env.no_proxy ?? process.env.NO_PROXY,
        SSL_CERT_FILE: process.env.SSL_CERT_FILE,
      },
    })
  } catch {
    throw new Error("Update failed. Check the Debian installer prerequisites, network access and available disk space.")
  } finally {
    await rm(work, { recursive: true, force: true })
  }
}
