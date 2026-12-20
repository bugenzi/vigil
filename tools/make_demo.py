#!/usr/bin/env python3
"""Made-up Claude Code chats, for screenshots that never show real ones.

    tools/make_demo.py DIR
    VIGIL_DEMO_DIR=DIR/claude VIGIL_SCREENSHOT=board.png build/vigil

Writes DIR/claude (a fake ~/.claude: projects/ and seen.json) and DIR/work
(the chats' folders). Ages are counted from now, so take the screenshot
right after: two chats need you, two are working, two finished earlier.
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


def chat(project, sid, title, lines, age, read=False):
    cwd = os.path.join(work, project)
    os.makedirs(cwd, exist_ok=True)
    folder = os.path.join(claude, "projects", "-demo-" + project)
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, sid + ".jsonl")
    with open(path, "w") as f:
        for line in [user(lines[0], cwd)] + lines[1:] + [{"type": "ai-title", "aiTitle": title}]:
            f.write(json.dumps(line) + "\n")
    t = now - age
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
