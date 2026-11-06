#!/usr/bin/env python3
"""Stand-in for GolfAI's upload server, so uploads can be tested on one machine.

    python3 tools/mock_server.py --port 8000 --out data/uploads

The emulator reaches it at http://10.0.2.2:8000/v1/upload . It only listens on this computer.
A repeat upload overwrites, so a retry can't create a duplicate. Standard library only.
"""
import argparse
import os
import re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SAFE_NAME = re.compile(r"^([A-Za-z0-9_-]+)__([A-Za-z0-9_.-]+)$")


def target_path(root, url_path):
    """Where an upload goes, or None for a bad name. The name comes from the network, so it's checked."""
    match = SAFE_NAME.match(url_path.rsplit("/", 1)[-1])
    if not match or ".." in match.group(2):
        return None
    return os.path.join(root, match.group(1), match.group(2))


def make_handler(root):
    class Handler(BaseHTTPRequestHandler):
        def do_PUT(self):
            target = target_path(root, self.path)
            length = self.headers.get("Content-Length")
            if target is None or length is None or not length.isdigit():
                self.send_error(400)
                return
            os.makedirs(os.path.dirname(target), exist_ok=True)
            temp = target + ".part"
            remaining = int(length)
            with open(temp, "wb") as out:
                while remaining > 0:
                    chunk = self.rfile.read(min(1 << 20, remaining))
                    if not chunk:
                        break
                    out.write(chunk)
                    remaining -= len(chunk)
            if remaining:  # the connection dropped: keep nothing, the phone will retry
                os.remove(temp)
                self.send_error(400)
                return
            os.replace(temp, target)
            self.send_response(200)
            self.send_header("Content-Length", "0")
            self.end_headers()

    return Handler


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument("--out", default="data/uploads")
    args = parser.parse_args()
    ThreadingHTTPServer(("127.0.0.1", args.port), make_handler(args.out)).serve_forever()


if __name__ == "__main__":
    main()
