import { expect, spyOn, test } from "bun:test"
import { install, releases } from "../src/services/fork-releases"

const version = "2.7.0-B.9.g72bc5f82cb.L"
const release = {
  tag_name: `pr-v${version}`,
  target_commitish: "72bc5f82cb" + "a".repeat(30),
  draft: false,
  prerelease: true,
  body: " Fix version display. ",
  published_at: "2026-12-31T12:00:00Z",
  assets: [{ name: "opencode-linux-x64-baseline.tar.gz", state: "uploaded", digest: "sha256:" + "b".repeat(64) }],
}

test("only published fork builds with matching revision and a single checksummed Linux binary appear", async () => {
  const list = [
    release,
    { ...release, tag_name: `beta-v${version}`, body: null },
    { ...release, tag_name: `main-v${version}`, prerelease: false },
    { ...release, tag_name: `main-v${version}` },
    { ...release, draft: true },
    { ...release, target_commitish: "e".repeat(40) },
    { ...release, tag_name: "v2.7.0" },
    { ...release, assets: [] },
    { ...release, assets: [...release.assets, ...release.assets] },
    { ...release, assets: [{ ...release.assets[0], digest: null }] },
  ]
  const request = spyOn(globalThis, "fetch").mockResolvedValue(Response.json(list))
  try {
    const result = await releases()
    expect(result.map((entry) => entry.tag)).toEqual([`pr-v${version}`, `beta-v${version}`, `main-v${version}`])
    expect(result[0]).toEqual({
      tag: release.tag_name,
      version,
      notes: "Fix version display.",
      published: release.published_at,
    })
    expect(result[1].notes).toBe("")
  } finally {
    request.mockRestore()
  }
})

test("running from source never installs over the user's executable", async () => {
  await expect(install(release.tag_name)).rejects.toThrow("per-user OpenCode installation")
})

test("newer publications appear first even when GitHub returns build 9 before 10", async () => {
  const newer = {
    ...release,
    tag_name: release.tag_name.replace("B.9.", "B.10."),
    published_at: "2027-01-01T12:00:00Z",
  }
  const request = spyOn(globalThis, "fetch").mockResolvedValue(Response.json([release, newer]))
  try {
    expect((await releases()).map((entry) => entry.tag)).toEqual([newer.tag_name, release.tag_name])
  } finally {
    request.mockRestore()
  }
})
