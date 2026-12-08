"""Serve playlist commands for tests that stub the remaining mpv operations."""
import json
from pathlib import Path
import resource
import socketserver
import sys

# Tighten only an unbounded process; a launcher's own (possibly larger) limit stands.
if resource.getrlimit(resource.RLIMIT_AS)[1] == resource.RLIM_INFINITY:
    resource.setrlimit(resource.RLIMIT_AS, (1_073_741_824, 1_073_741_824))
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


class PlaylistHandler(socketserver.StreamRequestHandler):
    def handle(self):
        for line in self.rfile:
            request = json.loads(line)
            command = request["command"]
            error = "property not found"
            if command[0] == "loadlist":
                rejected = Path(self.server.server_address).with_name("reject-playlist").exists()
                error = "loading failed" if rejected else "success"
            reply = dict(request_id=request["request_id"], error=error)
            self.wfile.write((json.dumps(reply) + "\n").encode())


with socketserver.UnixStreamServer(sys.argv[1], PlaylistHandler) as server:
    print("ready", flush=True)
    server.serve_forever()
