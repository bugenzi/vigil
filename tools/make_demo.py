#!/usr/bin/env python3
"""Made-up Claude Code chats, for screenshots that never show real ones.

    tools/make_demo.py DIR
    VIGIL_DEMO_DIR=DIR/claude VIGIL_SCREENSHOT=board.png build/vigil

Writes DIR/claude (a fake ~/.claude: projects/ and seen.json) and DIR/work
(the chats' folders). Ages are counted from now, so take the screenshot
right after: two chats need you, a few are working, and the rest finished
over the last week, across six projects.
"""
import json
import os
import shutil
import sys
import time

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "demo")
shutil.rmtree(root, ignore_errors=True)
claude = os.path.join(root, "claude")
work = os.path.join(root, "work")
now = time.time()


def user(text, cwd):
    return {"type": "user", "cwd": cwd, "message": {"role": "user", "content": text}}


def said(text, stop="end_turn"):
    return {"type": "assistant", "message": {"stop_reason": stop, "content": [{"type": "text", "text": text}]}}


def tool(i, name, inp):
    return {"type": "assistant", "message": {"stop_reason": "tool_use",
            "content": [{"type": "tool_use", "id": "t%d" % i, "name": name, "input": inp}]}}


def result(i, text="ok", error=False):
    block = {"type": "tool_result", "tool_use_id": "t%d" % i, "content": text}
    if error:
        block["is_error"] = True
    return {"type": "user", "message": {"content": [block]}}


def edit(i, path, old, new):
    return tool(i, "Edit", {"file_path": path, "old_string": old, "new_string": new})


def mock_screen(path, w, h, boxes):
    """A made-up screenshot: a dark page with flat boxes (x, y, w, h, rgb)."""
    import struct
    import zlib
    rows = []
    for y in range(h):
        row = bytearray(b"\x00")
        for x in range(w):
            c = (24, 26, 30)
            for bx, by, bw, bh, rgb in boxes:
                if bx <= x < bx + bw and by <= y < by + bh:
                    c = rgb
            row += bytes(c)
        rows.append(bytes(row))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b""))
    return path


def phone(path, button_top):
    """A phone-sized shop page: header, product, and the pay button."""
    return mock_screen(path, 180, 320, [
        (0, 0, 180, 28, (40, 44, 52)), (12, 44, 156, 110, (70, 76, 88)),
        (12, 166, 110, 10, (120, 126, 136)), (12, 184, 80, 8, (90, 96, 106)),
        (12, button_top, 156, 34, (210, 214, 218)), (12, 280, 156, 26, (52, 56, 64))])


seen = {}


def with_usage(line, sid, n, at):
    """What Claude Code writes on each reply: an id, the model, and the
    tokens it used, so the Usage panel has something to show."""
    line = json.loads(json.dumps(line))
    seed = sum(map(ord, sid)) + 7 * n
    model = "claude-haiku-4-5" if seed % 7 == 0 else "claude-sonnet-4-6" if seed % 4 == 0 else "claude-opus-5-5"
    line["timestamp"] = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(at))
    line["cwd"] = os.path.join(work, sid_project.get(sid, ""))
    msg = line["message"]
    msg["id"] = "msg_%s_%d" % (sid[:8], n)
    msg["model"] = model
    msg["usage"] = {"input_tokens": 40 + seed % 300, "output_tokens": 600 + (seed * 37) % 4200,
                    "cache_read_input_tokens": 20000 + (seed * 131) % 60000,
                    "cache_creation_input_tokens": 1500 + (seed * 17) % 9000}
    return line


sid_project = {}


def chat(project, sid, title, lines, age, read=False):
    cwd = os.path.join(work, project)
    os.makedirs(cwd, exist_ok=True)
    sid_project[sid] = project
    folder = os.path.join(claude, "projects", "-demo-" + project)
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, sid + ".jsonl")
    t = now - age
    with open(path, "w") as f:
        body = [user(lines[0], cwd)] + lines[1:]
        for n, line in enumerate(body + [{"type": "ai-title", "aiTitle": title}]):
            if line.get("type") == "assistant":
                line = with_usage(line, sid, n, t - (len(body) - n) * 40)
            f.write(json.dumps(line) + "\n")
    os.utime(path, (t, t))
    if read:
        seen[sid] = int(t * 1000) + 1000


shop = os.path.join(work, "shop-app")


def tree(base, layout):
    """Empty files laid out like a real project: {folder: [names]}."""
    for folder, names in layout.items():
        for name in names:
            path = os.path.join(base, folder, name)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            open(path, "a").close()


tree(shop, {
    "": ["package.json", "README.md", "tsconfig.json", "vite.config.ts"],
    "src": ["main.tsx", "App.tsx", "Checkout.tsx", "Banner.css", "Product.tsx", "routes.ts"],
    "src/components": ["Button.tsx", "Header.tsx", "Footer.tsx", "PriceTag.tsx", "Modal.tsx", "Spinner.tsx",
                       "CartIcon.tsx", "Rating.tsx", "Badge.tsx", "Toast.tsx"],
    "src/payments": ["applePay.ts", "stripe.ts", "paypal.ts", "receipt.ts", "currency.ts"],
    "src/cart": ["cart.ts", "cartStore.ts", "discounts.ts", "shipping.ts"],
    "src/api": ["client.ts", "products.ts", "orders.ts", "auth.ts"],
    "tests": ["checkout.test.ts", "cart.test.ts", "payments.test.ts", "product.test.ts", "discounts.test.ts",
              "header.test.ts"],
    "public": ["favicon.svg", "logo.svg", "robots.txt"],
    "docs": ["setup.md", "payments.md"],
})
chat("shop-app", "11111111-aaaa-4000-8000-000000000001", "Checkout button does nothing on mobile",
     ["The checkout button does nothing on my phone",
      tool(1, "Read", {"file_path": shop + "/src/Checkout.tsx"}), result(1),
      edit(2, shop + "/src/Checkout.tsx", "<Banner />\n<PayButton />", "<PayButton />\n<Banner />\n"), result(2),
      edit(3, shop + "/src/Banner.css", "z-index: 10;", "z-index: 1;\npointer-events: none;"), result(3),
      tool(4, "Bash", {"command": "npm test", "description": "Run the tests"}),
      result(4, "Tests: 42 passed, 42 total"),
      tool(5, "Bash", {"command": "npx playwright screenshot --device 'iPhone 13' localhost:3000/checkout screenshots/checkout-after.png"}),
      result(5, "Capturing screenshot into screenshots/checkout-after.png"),
      tool(6, "Read", {"file_path": shop + "/screenshots/checkout-after.png"}), result(6),
      said("Fixed it. The button sat under an invisible banner on small screens, so taps never reached it. "
           "I moved the banner below it. Before: screenshots/checkout-before.png, after: screenshots/checkout-after.png. "
           "Want me to add a test that taps it on a phone-sized screen?")],
     40)
phone(os.path.join(shop, "screenshots", "checkout-before.png"), 262)
phone(os.path.join(shop, "screenshots", "checkout-after.png"), 206)
chat("api-server", "22222222-bbbb-4000-8000-000000000002", "Clean up old log files",
     ["Free up disk space, the logs folder is huge",
      tool(1, "Bash", {"command": "du -sh logs/*"}), result(1),
      said("The logs folder holds 41 GB, mostly from last year."),
      tool(2, "Bash", {"command": "rm -rf logs/2025-*"})],
     70)
blog = os.path.join(work, "blog")
chat("blog", "33333333-cccc-4000-8000-000000000003", "Add a dark mode to the blog",
     ["Add a dark mode that follows the system setting",
      tool(1, "Read", {"file_path": blog + "/styles/theme.css"}), result(1),
      tool(2, "Grep", {"pattern": "background-color"}), result(2),
      edit(3, blog + "/styles/theme.css", "body { background: white; }", "@media (prefers-color-scheme: dark) {\n  body { background: #111; }\n}"), result(3),
      edit(4, blog + "/components/Header.astro", "<header>", "<header class=\"themed\">"), result(4),
      tool(5, "Bash", {"command": "npm run build"})],
     4)
vigil = os.path.join(work, "vigil")
chat("vigil", "44444444-dddd-4000-8000-000000000004", "Write tests for the board",
     ["Write tests for the new board",
      tool(1, "Read", {"file_path": vigil + "/src/sessions.cpp"}), result(1),
      tool(2, "Write", {"file_path": vigil + "/tests/board_tests.h", "content": "// tests\n"}), result(2),
      tool(3, "Bash", {"command": "bin/test"}), result(3)],
     8)
chat("shop-app", "55555555-eeee-4000-8000-000000000005", "Speed up the product page",
     ["The product page is slow",
      edit(1, shop + "/src/Product.tsx", "<img src={full} />", "<img src={small} srcSet={sizes} />"), result(1),
      tool(2, "Bash", {"command": "npm test"}), result(2, "2 failed, 40 passed", error=True),
      said("Images were full size. I now serve small ones to phones. The page loads in 1.2 s instead of 4.8 s. "
           "Two image tests fail because they expect the old size.")],
     3 * 3600, read=True)
chat("blog", "66666666-ffff-4000-8000-000000000006", "Fix broken links in old posts",
     ["Some old posts have broken links",
      said("Fixed 14 broken links across 9 posts. Two sites no longer exist, so I linked to archived copies.")],
     7 * 3600, read=True)

# Two more chats working in shop-app at the same time, for the map.
chat("shop-app", "77777777-aaaa-4000-8000-000000000007", "Add Apple Pay to checkout",
     ["Add Apple Pay as a payment option at checkout",
      tool(1, "Read", {"file_path": shop + "/src/payments/stripe.ts"}), result(1),
      tool(2, "Write", {"file_path": shop + "/src/payments/applePay.ts",
                        "content": "export function applePay() {\n  // ...\n}\n"}), result(2),
      edit(3, shop + "/src/Checkout.tsx", "<PayButton />", "<PayButton />\n<ApplePayButton />")],
     5)
chat("shop-app", "88888888-bbbb-4000-8000-000000000008", "Free shipping over 50 euro",
     ["Make shipping free for orders over 50 euro",
      tool(1, "Read", {"file_path": shop + "/src/cart/shipping.ts"}), result(1),
      tool(2, "Read", {"file_path": shop + "/tests/cart.test.ts"})],
     6)

# More chats across more projects, so the chat list looks like a real
# week: a few finished today, some from yesterday, and older ones that
# fold into "Earlier".
DAY = 24 * 3600


def finished(project, n, title, ask, answer, age):
    sid = "%08x-%04x-4000-8000-%012x" % (0x90000000 + n, 0x1000 + n, n)
    chat(project, sid, title, [ask, said(answer)], age, read=True)


finished("shop-app", 1, "Rename the cart store", "Rename cartStore to basket",
         "Renamed it in 6 files. Tests pass.", 1 * DAY + 3600)
finished("shop-app", 2, "Add a size guide to the product page", "Add a size guide",
         "Added a size guide under the price, with a table for shoes and shirts.", 3 * DAY)
finished("shop-app", 3, "Fix the price rounding in euros", "Prices show 9.989 instead of 9.99",
         "Prices now round to two places everywhere.", 5 * DAY)
finished("api-server", 4, "Add rate limits to the login route", "Add rate limits to login",
         "Login now allows 10 tries a minute per address.", 5 * 3600)
finished("api-server", 5, "Move secrets out of the config file", "Move secrets to env vars",
         "Secrets now come from the environment. I updated the README.", 4 * DAY)
finished("blog", 6, "Write a post about the new theme", "Draft a post about the dark mode",
         "Drafted the post in posts/dark-mode.md, about 600 words.", 2 * DAY + 4 * 3600)
finished("photo-sync", 7, "Sync only new photos", "Only upload photos that changed",
         "It now compares file hashes and skips photos it already sent.", 2 * 3600)
finished("photo-sync", 8, "Show progress while uploading", "Show how far the upload is",
         "A progress line shows files done, files left and the speed.", 26 * 3600)
finished("photo-sync", 9, "Retry when the network drops", "Retry uploads when wifi drops",
         "Uploads retry three times with a short wait in between.", 6 * DAY)
finished("vigil", 10, "Make the help page easier to read", "Bigger text on the help page",
         "The help page uses the base size and more space between lines.", 30 * 3600)
finished("vigil", 11, "Remember the window size", "Remember the window size between runs",
         "Vigil now opens at the size you left it.", 8 * DAY)
finished("home-lab", 12, "Back up the media server every night", "Nightly backups for the media server",
         "A timer runs the backup at 3:00 and keeps the last 7 copies.", 3 * DAY + 3600)
finished("home-lab", 13, "Update the router firmware notes", "Write down how to update the router",
         "Wrote docs/router.md with the steps and the rollback plan.", 9 * DAY)
# One chat that uses a bit of everything, for the colours of each kind of
# step: commands, edits, reads, a helper agent, a message to it, the web,
# a skill, and a reply with code in it.
api = os.path.join(work, "api-server")
chat("api-server", "aaaaaaaa-1111-4000-8000-00000000000a", "Add a health check endpoint",
     ["Add a /health endpoint and check how others do it",
      tool(1, "WebSearch", {"query": "express health check endpoint best practice"}), result(1),
      tool(2, "WebFetch", {"url": "https://expressjs.com/en/advanced/healthcheck-graceful-shutdown.html",
                           "prompt": "How should a health check respond?"}), result(2),
      tool(3, "Grep", {"pattern": "app.get\\(", "path": "src"}), result(3),
      tool(4, "Read", {"file_path": api + "/src/server.ts"}), result(4),
      tool(5, "Agent", {"description": "Check the database ping", "subagent_type": "Explore",
                        "prompt": "Find how the db client pings"}), result(5, "agentId: a3f9c2e71b04d8e5"),
      tool(6, "SendMessage", {"to": "a3f9c2e71b04d8e5", "message": "Also check the Redis client"}), result(6),
      edit(7, api + "/src/server.ts", "app.listen(port);",
           "app.get('/health', (req, res) => res.json({ ok: true }));\napp.listen(port);"), result(7),
      tool(8, "Bash", {"command": "npm test -- --grep 'health' --reporter dot",
                       "description": "Run the health tests"}), result(8, "3 passing"),
      tool(9, "Skill", {"skill": "superwhisper"}), result(9),
      tool(10, "Bash", {"command": "git commit -m \"Add /health endpoint\" && git log -1 --format=%H"}),
      result(10, "[main 4e1d2b9] Add /health endpoint\n4e1d2b9c7a0f13e88d2b6f1c09a7e5d3b2c1f0aa"),
      said("Added `/health`. It answers with `{ ok: true }` and checks the database first:\n\n"
           "```ts\n// Health check: 200 when the database answers\napp.get('/health', async (req, res) => {\n"
           "  const ok = await db.ping({ timeout: 500 });\n  res.status(ok ? 200 : 503).json({ ok, at: Date.now() });\n});\n```\n\n"
           "Run it with:\n\n```sh\n# start the server, then ask it\nnpm run dev &\ncurl -s localhost:3000/health | jq .ok\n```\n\n"
           "Committed as 4e1d2b9. The helper (agent a3f9c2e71b04d8e5) found the Redis client has no ping, so I left it out.")],
     2 * 3600, read=True)
photo = os.path.join(work, "photo-sync")
chat("photo-sync", "99999999-cccc-4000-8000-000000000009", "Make thumbnails for the album page",
     ["Make small thumbnails for the album page",
      tool(1, "Read", {"file_path": photo + "/src/album.py"}), result(1),
      tool(2, "Grep", {"pattern": "def resize"}), result(2),
      edit(3, photo + "/src/thumbs.py", "pass", "img.thumbnail((320, 320))"), result(3),
      tool(4, "Bash", {"command": "pytest tests/test_thumbs.py"}), result(4, "3 passed"),
      edit(5, photo + "/src/album.py", "full", "thumb")],
     3)

os.makedirs(claude, exist_ok=True)
with open(os.path.join(claude, "seen.json"), "w") as f:
    json.dump({"since": 0, "chats": seen}, f)

# The working chats and the log clean-up run in a terminal. Their records
# name pid 1, which is always running, so Vigil treats them as live.
stat = open("/proc/1/stat").read()
start = stat[stat.rindex(")") + 2:].split(" ")[19]
os.makedirs(os.path.join(claude, "sessions"), exist_ok=True)
for n, (sid, status) in enumerate([("33333333-cccc-4000-8000-000000000003", "busy"),
                                   ("44444444-dddd-4000-8000-000000000004", "busy"),
                                   ("77777777-aaaa-4000-8000-000000000007", "busy"),
                                   ("88888888-bbbb-4000-8000-000000000008", "waiting"),
                                   ("99999999-cccc-4000-8000-000000000009", "busy"),
                                   ("22222222-bbbb-4000-8000-000000000002", "waiting")]):
    with open(os.path.join(claude, "sessions", "%d.json" % (1 + n)), "w") as f:
        json.dump({"pid": 1, "sessionId": sid, "status": status, "procStart": start}, f)

# Steering is on, and the log clean-up asks through Vigil's hook, so its
# card shows Allow and Deny.
hook = lambda flag, t: [{"matcher": "*", "hooks": [{"type": "command", "command": "vigil " + flag, "timeout": t}]}]
with open(os.path.join(claude, "settings.json"), "w") as f:
    json.dump({"hooks": {"PreToolUse": hook("--steer-hook", 5),
                         "PermissionRequest": hook("--permission-hook", 90)}}, f)
os.makedirs(os.path.join(claude, "state", "ask"), exist_ok=True)
with open(os.path.join(claude, "state", "ask", "22222222-bbbb-4000-8000-000000000002.json"), "w") as f:
    json.dump({"request": "demo", "tool": "Bash", "words": "Running rm -rf logs/2025-*",
               "detail": "rm -rf logs/2025-*", "at": int(now * 1000), "until": int((now + 48) * 1000)}, f)
print(claude)
