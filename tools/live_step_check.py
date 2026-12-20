#!/usr/bin/env python3
"""Checks that a new step slides onto a working card while Vigil runs.

    tools/make_demo.py DIR
    tools/live_step_check.py build/vigil DIR out.png

Starts Vigil offscreen on the demo chats, writes one new step ("Editing
LIVE-NEW-STEP.css") into the dark mode chat's log two seconds later, and
saves the window three seconds after that. The step should be on top of
that card's strip.
"""
import json
import os
import subprocess
import sys
import time

app, demo, out = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3])
log = os.path.join(demo, "claude/projects/-demo-blog/33333333-cccc-4000-8000-000000000003.jsonl")
env = dict(os.environ, QT_QPA_PLATFORM="offscreen", VIGIL_DEMO_DIR=os.path.join(demo, "claude"),
           VIGIL_SCREENSHOT=out, VIGIL_SCREENSHOT_DELAY="5000")
p = subprocess.Popen(["timeout", "25", app], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(2.0)
with open(log, "a") as f:
    f.write(json.dumps({"type": "user", "message": {"content": [
        {"type": "tool_result", "tool_use_id": "t5", "content": "built"}]}}) + "\n")
    f.write(json.dumps({"type": "assistant", "message": {"stop_reason": "tool_use", "content": [
        {"type": "tool_use", "id": "t6", "name": "Edit",
         "input": {"file_path": "/x/blog/styles/LIVE-NEW-STEP.css", "old_string": "a", "new_string": "b"}}]}}) + "\n")
sys.exit(p.wait())
