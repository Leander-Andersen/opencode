"""Exercise an isolated compiled OpenCode through Chromium, without a model account."""

import base64
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time

from playwright.sync_api import sync_playwright


def check_updates(page, origin, token, version):
    url = origin + "/api/fork/update"
    headers = {"Authorization": "Basic " + token, "X-OpenCode-Update": "invalid"}
    assert page.request.post(url).status == 401
    assert page.request.post(url, headers={**headers, "Authorization": "Basic wrong"}).status == 401
    assert page.request.post(url, headers={"Authorization": headers["Authorization"]}).status == 403
    assert page.request.post(url, headers={**headers, "Sec-Fetch-Site": "cross-site"}).status == 403
    assert page.request.post(url, headers=headers).status == 409  # unmanaged test process

    # Simulate the catalog without depending on live releases or restarting the CI server.
    def catalog(route):
        assert route.request.headers["authorization"] == headers["Authorization"]
        assert route.request.headers["x-opencode-update"] == "list"
        route.fulfill(json={"enabled": True, "current": version, "releases": [
            {"tag": "pr-v" + v, "version": v, "notes": notes, "published": "2026-01-01"}
            for v, notes in [(version, "Installed"), ("1.2.3", "<b>Selected release</b>")]
        ]})

    page.route(origin + "/api/fork/releases", catalog)
    page.evaluate("window.dispatchEvent(new Event('opencode-server-updates'))")
    dialog = page.locator("#server-updates")
    dialog.locator("select").wait_for(state="visible")
    button = dialog.get_by_role("button", name="Update", exact=True)
    assert button.is_disabled()
    dialog.locator("select").select_option("pr-v1.2.3")
    assert dialog.locator("article").inner_text() == "<b>Selected release</b>"
    assert button.is_enabled()
    page.once("dialog", lambda prompt: prompt.accept())
    with page.expect_request(url) as pending:
        button.click()
    assert pending.value.headers["x-opencode-update"] == "pr-v1.2.3"
    dialog.get_by_text("Automatic restart unavailable", exact=False).wait_for()
    dialog.get_by_role("button", name="Close").click()


def simulate(origin, password, version):
    token = base64.b64encode(f"opencode:{password}".encode()).decode()
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(
            executable_path=shutil.which("google-chrome") or shutil.which("chromium"),
            args=["--enable-unsafe-swiftshader", "--enable-unsafe-webgpu", "--use-angle=swiftshader"],
        )
        page = browser.new_page()
        page.route("**/*", lambda route: route.continue_() if route.request.url.startswith(origin + "/") else route.abort())
        response = page.goto(origin, wait_until="domcontentloaded")
        assert response.ok and page.title() == "OpenCode"
        assert page.request.get(origin + "/api/info").status == 401
        page.evaluate(
            """async ({token, version}) => {
              async function request(path, method = 'GET', body, expected = 200) {
                const res = await fetch('/api/' + path, {
                  method,
                  headers: {Authorization: 'Basic ' + token, 'Content-Type': 'application/json'},
                  body: JSON.stringify(body)
                })
                if (res.status !== expected) throw Error(method + ' ' + path + ': ' + res.status)
                if (expected === 200) return res.json()
              }
              const info = await request('info')
              if (info.version !== version) throw Error('Unexpected server version: ' + info.version)
              const session = await request('session', 'POST', {title: 'First session'})
              const path = 'session/' + encodeURIComponent(session.data.id)
              await request(path, 'PATCH', {title: 'Renamed'}, 204)
              if ((await request(path)).data.title !== 'Renamed') throw Error('Rename was lost')
              await request(path, 'DELETE', undefined, 204)
              await request(path, 'GET', undefined, 404)
              const wasm = await fetch('/app_bg.wasm')
              if (!wasm.ok || !WebAssembly.validate(await wasm.arrayBuffer())) throw Error('Invalid WebAssembly')
            }""",
            {"token": token, "version": version},
        )
        # Exercise the UI's sign-in link without sending the token in an HTTP URL.
        page.evaluate("secret => history.replaceState(null, '', '#token=' + secret)", password)
        with page.expect_response(
            lambda r: r.url.split("?")[0] == origin + "/api/info" and r.status == 200,
            timeout=90000,
        ):
            page.reload(wait_until="domcontentloaded")
        page.locator("canvas").first.wait_for(state="visible", timeout=60000)
        assert "#" not in page.url
        if version.endswith(".L"):
            check_updates(page, origin, token, version)
        browser.close()


def main(binary, version):
    with tempfile.TemporaryDirectory() as home, socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        password = secrets.token_hex(32)
        env = dict(HOME=home, PATH=os.environ["PATH"], OPENCODE_PASSWORD=password, OPENCODE_DISABLE_AUTOUPDATE="1")
        with subprocess.Popen(
            [binary, "serve", "--hostname", "127.0.0.1", "--port", str(port)],
            env=env, cwd=home, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        ) as server:
            try:
                for _ in range(120):
                    if server.poll() is not None:
                        raise RuntimeError("Server exited during startup")
                    try:
                        with socket.create_connection(("127.0.0.1", port), timeout=1):
                            break
                    except OSError:
                        time.sleep(0.25)
                else:
                    raise TimeoutError("Server startup timed out")
                simulate(f"http://127.0.0.1:{port}", password, version)
                print(f"{version} passed browser and session checks")
            finally:
                server.terminate()
                try:
                    server.wait(10)
                except subprocess.TimeoutExpired:
                    server.kill()


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(), sys.argv[2])
