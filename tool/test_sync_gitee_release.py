"""用本机假 Gitee 检查同步脚本：卡住会重试、已有的跳过、清单最后传。"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import unittest

SCRIPT = Path(__file__).with_name("sync_gitee_release.py")
NAMES = ["a-full-arm64.apk", "b.apk", "c.ipa", "guga-watch.json", "SHA256SUMS.txt"]


class SyncTest(unittest.TestCase):
    def sync(self, *, release=True, have=(), hang=None, always=False, land=False, wrong=False):
        """hang：这个文件的上传卡住（always 每次都卡；land 卡住但其实已收下）。"""
        state = {"release": release, "assets": {n: len(n) for n in have}, "order": [], "hung": 0, "created": 0}

        class Fake(BaseHTTPRequestHandler):
            def log_message(self, *_): pass

            def reply(self, data):
                body = json.dumps(data).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self):
                if "/tags/" in self.path:
                    return self.reply({"id": 7} if state["release"] else None)
                self.reply([{"name": n, "size": s} for n, s in state["assets"].items()])

            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"]))
                if not self.path.endswith("attach_files"):
                    state.update(release=True, created=state["created"] + 1)
                    return self.reply({"id": 7})
                name = re.search(rb'filename="([^"]+)"', body)[1].decode()
                if name == hang and (always or not state["hung"]):
                    state["hung"] += 1
                    if land:
                        state["assets"][name] = len(name)
                    time.sleep(3)
                    return
                state["order"].append(name)
                state["assets"][name] = 1 if wrong else len(name)
                self.reply({"name": name})

        server = ThreadingHTTPServer(("127.0.0.1", 0), Fake)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory() as tmp:
                for n in NAMES:
                    Path(tmp, n).write_text(n)
                notes = Path(tmp, "notes.md")
                notes.write_text("说明", encoding="utf-8")
                done = subprocess.run(
                    [sys.executable, str(SCRIPT), "v9.9.9", tmp, str(notes)], capture_output=True, text=True,
                    encoding="utf-8", env={**os.environ, "PYTHONUTF8": "1", "GITEE_TOKEN": "secret-token", "GITEE_REPO": "o/r",
                                           "GITEE_API": f"http://127.0.0.1:{server.server_port}", "GITEE_UPLOAD_TIMEOUT": "1"})
        finally:
            server.shutdown()
            server.server_close()
        self.assertNotIn("secret-token", done.stdout + done.stderr)
        return done, state

    def test_creates_release_and_uploads_manifest_last(self):
        done, state = self.sync(release=False)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual((state["created"], state["order"]), (1, NAMES))

    def test_resumes_and_retries_a_stuck_upload(self):
        done, state = self.sync(have=NAMES[:1], hang="b.apk")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual((state["created"], state["hung"], state["order"]), (0, 1, NAMES[1:]))

    def test_does_not_duplicate_a_file_that_landed(self):
        done, state = self.sync(hang="b.apk", land=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertNotIn("b.apk", state["order"])

    def test_gives_up_before_the_manifest(self):
        done, state = self.sync(hang="b.apk", always=True)
        self.assertNotEqual(done.returncode, 0)
        self.assertNotIn("SHA256SUMS.txt", state["assets"])

    def test_reports_size_mismatch(self):
        done, _ = self.sync(wrong=True)
        self.assertNotEqual(done.returncode, 0)


if __name__ == "__main__":
    unittest.main()
