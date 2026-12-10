#!/usr/bin/env python3
"""llama-guard — tiny watchdog daemon that restarts llama-server on demand.

Deployed by the llama-server Ansible role. The nginx SSE guard (see
templates/llama-server-nginx.conf.j2) watches streamed chat-completion
responses; when the model degenerates into a long run of '/' characters it
POSTs /restart to this daemon over a Unix socket. The daemon enforces a
cooldown and runs `systemctl restart <service>`.

Protocol (minimal HTTP over AF_UNIX, so `curl --unix-socket` works too):

    GET  /health    -> 200 {"status": "ok", ...}
    POST /restart   -> 202 {"status": "restarting"}
                       429 {"status": "cooldown", "retry_after": N}
                       409 {"status": "restarting"}   (restart in flight)

Manual test:
    curl --unix-socket /run/llama-guard/guard.sock http://localhost/health
    curl --unix-socket /run/llama-guard/guard.sock -XPOST http://localhost/restart

Stdlib only; logs to syslog (ident "llama-guard") with a stderr fallback.
Runs as root so it can restart llama-server; the socket is restricted to
root:<socket-group> 0660 (nginx workers).
"""

import argparse
import grp
import json
import logging
import logging.handlers
import os
import signal
import socketserver
import subprocess
import sys
import threading
import time

# systemctl restart must not hang forever (a wedged unit would otherwise pin
# the restart thread and block every later request via the `restarting` flag).
RESTART_TIMEOUT = 600

REASON_PHRASE = {
    200: "OK",
    202: "Accepted",
    404: "Not Found",
    409: "Conflict",
    429: "Too Many Requests",
}


class GuardState:
    """Cooldown / in-flight bookkeeping shared across request threads."""

    def __init__(self, cooldown, service):
        self.cooldown = cooldown
        self.service = service
        self.lock = threading.Lock()
        self.last_restart = 0.0  # epoch of the last accepted restart request
        self.restarting = False

    def request_restart(self):
        """Returns (accepted, info-dict)."""
        with self.lock:
            now = time.time()
            if self.restarting:
                return False, {"status": "restarting",
                               "detail": "restart already in progress"}
            elapsed = now - self.last_restart
            if elapsed < self.cooldown:
                return False, {
                    "status": "cooldown",
                    "retry_after": int(self.cooldown - elapsed) + 1,
                }
            self.last_restart = now
            self.restarting = True
            return True, {"status": "restarting"}

    def finish_restart(self):
        with self.lock:
            self.restarting = False

    def snapshot(self):
        with self.lock:
            return {
                "service": self.service,
                "cooldown": self.cooldown,
                "last_restart": self.last_restart or None,
                "restarting": self.restarting,
            }


def do_restart(state, log):
    cmd = ["systemctl", "restart", state.service]
    log.info("restarting %s (%s)", state.service, " ".join(cmd))
    try:
        proc = subprocess.run(
            cmd, capture_output=True, text=True, timeout=RESTART_TIMEOUT
        )
        if proc.returncode == 0:
            log.info("restart of %s succeeded", state.service)
        else:
            log.error("restart of %s failed rc=%d: %s",
                      state.service, proc.returncode, proc.stderr.strip())
    except subprocess.TimeoutExpired:
        log.error("restart of %s timed out after %ds",
                  state.service, RESTART_TIMEOUT)
    except OSError as exc:
        log.error("could not run %s: %s", cmd[0], exc)
    finally:
        state.finish_restart()


class GuardHandler(socketserver.StreamRequestHandler):
    """Speaks just enough HTTP/1.1 for curl and ngx.socket.tcp clients."""

    server_version = "llama-guard/1.0"

    def handle(self):
        try:
            self.request.settimeout(15)
            line = self.rfile.readline(8192).decode("utf-8", "replace").strip()
        except OSError:
            return
        if not line:
            return
        # Drain request headers (best effort) so clients see a clean close.
        try:
            while True:
                header = self.rfile.readline(8192)
                if header in (b"\r\n", b"\n", b""):
                    break
        except OSError:
            pass

        parts = line.split()
        method = parts[0] if parts else ""
        path = parts[1] if len(parts) > 1 else ""
        path = path.split("?", 1)[0].rstrip("/")

        log = self.server.log
        if path == "/health":
            self._respond(200, {"status": "ok", **self.server.state.snapshot()})
        elif path == "/restart":
            accepted, info = self.server.state.request_restart()
            if accepted:
                log.info("restart requested via %s %s", method, path)
                threading.Thread(
                    target=do_restart,
                    args=(self.server.state, log),
                    daemon=True,
                    name="restart",
                ).start()
                self._respond(202, info)
            else:
                log.warning("restart request declined: %s", info.get("status"))
                self._respond(429 if info["status"] == "cooldown" else 409, info)
        else:
            self._respond(404, {"status": "not-found", "detail": path})

    def _respond(self, code, body):
        payload = json.dumps(body).encode()
        reason = REASON_PHRASE.get(code, "OK")
        head = (
            "HTTP/1.1 %d %s\r\n"
            "Content-Type: application/json\r\n"
            "Content-Length: %d\r\n"
            "Connection: close\r\n"
            "\r\n" % (code, reason, len(payload))
        )
        try:
            self.wfile.write(head.encode() + payload)
            self.wfile.flush()
        except OSError:
            pass


class GuardServer(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True

    def __init__(self, socket_path, log, state):
        self.log = log
        self.state = state
        directory = os.path.dirname(socket_path)
        if directory and not os.path.isdir(directory):
            os.makedirs(directory, mode=0o755, exist_ok=True)
        if os.path.exists(socket_path):
            os.unlink(socket_path)
        super().__init__(socket_path, GuardHandler)


def main():
    parser = argparse.ArgumentParser(
        description="llama-server restart guard daemon")
    parser.add_argument("--socket", default="/run/llama-guard/guard.sock",
                        help="unix socket path to listen on")
    parser.add_argument("--cooldown", type=int, default=300,
                        help="minimum seconds between restarts")
    parser.add_argument("--service", default="llama-server",
                        help="systemd unit to restart")
    parser.add_argument("--socket-group", default="www-data",
                        help="unix group allowed to connect (nginx workers)")
    args = parser.parse_args()

    log = logging.getLogger("llama-guard")
    log.setLevel(logging.INFO)
    try:
        handler = logging.handlers.SysLogHandler(address="/dev/log")
        handler.setFormatter(logging.Formatter(
            "llama-guard[%(process)d]: %(message)s"))
    except OSError:
        handler = logging.StreamHandler(sys.stderr)
        handler.setFormatter(logging.Formatter(
            "%(asctime)s llama-guard: %(message)s"))
    log.addHandler(handler)

    state = GuardState(args.cooldown, args.service)
    server = GuardServer(args.socket, log, state)

    # Make the socket reachable by the nginx worker user only.
    try:
        gid = grp.getgrnam(args.socket_group).gr_gid
        os.chown(args.socket, 0, gid)
        os.chmod(args.socket, 0o660)
    except (KeyError, OSError) as exc:
        log.warning("could not set socket group %s (%s); "
                    "nginx may not be able to connect", args.socket_group, exc)

    def shutdown(signum, _frame):
        log.info("received SIG%s, shutting down", signum)
        # serve_forever() runs in the main thread; shut it down from here.
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, shutdown)
    signal.signal(signal.SIGINT, shutdown)

    log.info("listening on %s (service=%s cooldown=%ds group=%s)",
             args.socket, args.service, args.cooldown, args.socket_group)
    try:
        server.serve_forever(poll_interval=0.5)
    finally:
        server.server_close()
        try:
            os.unlink(args.socket)
        except OSError:
            pass
    log.info("stopped")


if __name__ == "__main__":
    main()
