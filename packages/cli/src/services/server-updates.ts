import { HttpServerResponse, type HttpServerRequest } from "effect/http"
import { execFile } from "node:child_process"
import { timingSafeEqual } from "node:crypto"
import { promisify } from "node:util"
import { OPENCODE_VERSION } from "../version"
import * as Fork from "./fork-releases"

async function managed() {
  if (!Fork.supported()) return false
  const result = await promisify(execFile)(
    "/usr/bin/systemctl",
    ["show", "opencode.service", "--property=MainPID,Restart"],
    { timeout: 5000 },
  ).catch(() => undefined)
  const lines = result?.stdout.split("\n")
  return lines?.includes("Restart=always") && lines.includes(`MainPID=${process.pid}`)
}

function reply(status: number, body: object) {
  return HttpServerResponse.jsonUnsafe(body, { status, headers: { "cache-control": "no-store" } })
}

// Web shell routes precede API middleware. Accept only the configured server password,
// never a generated session credential, a URL token or cross-origin browser requests.
export function serverUpdates(password?: string) {
  const expected = Buffer.from("Basic " + Buffer.from("opencode:" + password).toString("base64"))
  let busy = false
  return async (request: Pick<HttpServerRequest.HttpServerRequest, "headers" | "method">, path: string) => {
    const auth = Buffer.from(request.headers.authorization ?? "")
    if (!password || auth.length !== expected.length || !timingSafeEqual(auth, expected))
      return reply(401, { error: "Sign in with the configured server password to manage updates." })
    const site = request.headers["sec-fetch-site"]
    const tag = request.headers["x-opencode-update"]
    if (!tag || (site && site !== "same-origin")) return reply(403, { error: "Open this server directly." })
    const list = path === "/api/fork/releases"
    if (list ? request.method !== "GET" || tag !== "list" : request.method !== "POST")
      return reply(405, { error: "Invalid update request." })
    if (busy) return reply(409, { error: "An update is already in progress." })
    busy = true
    try {
      const enabled = !!(await managed())
      if (list) {
        const releases = await Fork.releases()
        busy = false
        return reply(200, { current: OPENCODE_VERSION, enabled, releases })
      }
      if (!enabled) {
        busy = false
        return reply(409, { error: "Automatic restart unavailable. Check the installation and systemd service." })
      }
      await Fork.install(tag)
      // Allow the response to flush. The confirmed system unit restarts the foreground process.
      setTimeout(() => process.kill(process.pid, "SIGTERM"), 1500)
      return reply(202, { restarting: true })
    } catch {
      busy = false
      return reply(502, {
        error: list
          ? "Could not load releases from GitHub. Try again later."
          : "Installation failed. Check the release, network, disk space and installer dependencies.",
      })
    }
  }
}
