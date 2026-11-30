#!/usr/bin/env python3
"""MCP relay in front of the Cinema 4D Agent, run by `rk-c4d-agent mcp`.

Usage:
    rk-c4d-agent-relay.py <path-to-rk-c4d-agent>

A client starts one relay per session and talks MCP to it over stdio. The relay
answers the handshake and the tool list from a cache, so a session connects
whether or not the Agent is running, and a session that never uses Cinema 4D
costs nothing. On the first tool call it starts the Agent, takes the lock, and
connects to the Agent through `rk-c4d-agent upstream`, which is Maxon's own
stdio relay run on the Mac.

Every tool call goes through the lock, so sessions take turns even when they
don't know about each other. A session that's busy elsewhere gets a tool error
saying so, and waits its turn with `rk-c4d-agent lock --wait`. After a few idle
minutes the relay saves the session's document into the session's folder on
the Mac and releases the lock, so a session waiting on its user doesn't block
the others. When the session comes back, the relay reopens its document if
another session used the Agent in between.

Taking the lock leaves the Agent with exactly one document open, the session's
own. That's how the relay tells whether its document is still the active one,
since `list_documents` doesn't say which document is active.
"""

import json
import os
import posixpath
import re
import signal
import subprocess
import sys
import threading
import time

# How long a session can go without a tool call before it gives up the lock.
# Polling a render counts as a call, and a call in progress is never idle.
IDLE_SECONDS = int(os.environ.get("C4D_AGENT_IDLE", "300"))
SAVE_NAME = "session.c4d"
CACHE_PATH = os.path.join(
    os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"),
    "rk-c4d-agent",
    "server.json",
)
LOCK_BUSY = 75
# The tools that render to an `output_path`, and the image extensions they
# recognize in one
RENDER_TOOLS = ("start_render", "render_to_file_blocking")
IMAGE_EXTENSIONS = (".png", ".jpg", ".tif", ".bmp", ".exr", ".psd")
# Where renders and saved scenes are copied, under the session's working
# directory, as `rk-c4d-render` writes them
RENDERS_DIR = "renders"
# How often a working session marks its lock as used. Anyone can take over a
# lock that's gone 10 minutes without it, so this keeps well inside that.
TOUCH_SECONDS = 60
DEFAULT_INIT = {
    "protocolVersion": "2025-06-18",
    "capabilities": {},
    "clientInfo": {"name": "rk-c4d-agent", "version": "1"},
}
INSTRUCTIONS_NOTE = (
    "\n\nThis server is shared with other Claude sessions through "
    "`rk-c4d-agent`, which gives the Agent to one session at a time. Follow any "
    "`[rk-c4d-agent]` notice in a tool result. Every path is on the Mac running "
    "the Agent: write files under the folder `rk-c4d-agent dir` prints."
)


def log(message):
    sys.stderr.write("[rk-c4d-agent] " + message + "\n")
    sys.stderr.flush()


class UpstreamError(Exception):
    pass


class ToolError(Exception):
    pass


class Relay:
    def __init__(self, script):
        self.script = script
        self.out_lock = threading.Lock()
        # Held for every tool call and for releasing the lock, so the idle
        # release never runs in the middle of a call
        self.turn = threading.RLock()
        self.upstream = None
        self.next_id = 0
        self.client_init = None
        self.cache_refreshed = False
        self.holding = False
        # Why the workspace has to be checked before the next call: "acquired"
        # after taking the lock, "suspect" after an upstream failure
        self.check = None
        self.used = False
        self.saved = False
        self.folder = None
        self.agent_session = None
        self.last_activity = time.time()
        self.touched_at = 0
        # `start_render` images not copied back yet, mapped to their scenes
        self.pending = {}
        # Claude starts the relay in the session's working directory
        self.renders = os.path.join(os.getcwd(), RENDERS_DIR)
        # Pin the session id while the session's `claude` process is still an
        # ancestor, since an unlock at exit can run after it's gone
        result = self.run("whoami")
        if result.returncode == 0:
            os.environ["RK_C4D_AGENT_SESSION"] = result.stdout.strip()

    # Plumbing

    def run(self, *args):
        return subprocess.run(
            [self.script, *args],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
        )

    def run_checked(self, *args):
        result = self.run(*args)
        if result.returncode != 0:
            raise RuntimeError(
                result.stderr.strip() or "`rk-c4d-agent %s` failed" % " ".join(args)
            )
        return result.stdout.strip()

    def write(self, message):
        line = json.dumps(message, separators=(",", ":")) + "\n"
        with self.out_lock:
            sys.stdout.write(line)
            sys.stdout.flush()

    def respond(self, request_id, result):
        self.write({"jsonrpc": "2.0", "id": request_id, "result": result})

    def respond_text(self, request_id, text):
        self.respond(
            request_id,
            {
                "content": [{"type": "text", "text": "[rk-c4d-agent] " + text}],
                "isError": True,
            },
        )

    # Upstream

    def upstream_alive(self):
        return self.upstream is not None and self.upstream.poll() is None

    def ensure_upstream(self):
        if self.upstream_alive():
            return
        self.upstream = subprocess.Popen(
            [self.script, "upstream"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            bufsize=1,
        )
        init = self.request("initialize", self.client_init or DEFAULT_INIT)
        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        if not self.cache_refreshed:
            tools = self.request("tools/list", {})
            self.save_cache({"initialize": init, "tools": tools})
            self.cache_refreshed = True

    def send(self, message):
        try:
            self.upstream.stdin.write(json.dumps(message) + "\n")
            self.upstream.stdin.flush()
        except (BrokenPipeError, OSError) as error:
            raise UpstreamError("lost the connection to the Agent (%s)" % error)

    def exchange(self, message):
        """Send a request upstream and return its reply."""
        self.send(message)
        while True:
            line = self.upstream.stdout.readline()
            if not line:
                raise UpstreamError("lost the connection to the Agent")
            try:
                reply = json.loads(line)
            except ValueError:
                continue
            if reply.get("id") == message["id"]:
                return reply

    def request(self, method, params):
        self.next_id += 1
        reply = self.exchange(
            {
                "jsonrpc": "2.0",
                "id": "rk-c4d-agent-%d" % self.next_id,
                "method": method,
                "params": params,
            }
        )
        if "error" in reply:
            raise UpstreamError(reply["error"].get("message", str(reply["error"])))
        return reply["result"]

    def tool(self, name, arguments=None):
        result = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        if result.get("isError"):
            text = " ".join(c.get("text", "") for c in result.get("content", []))
            raise ToolError("%s failed: %s" % (name, text))
        if "structuredContent" in result:
            return result["structuredContent"]
        return json.loads(result["content"][0]["text"])

    # Cache

    def load_cache(self):
        try:
            with open(CACHE_PATH, encoding="utf-8") as handle:
                return json.load(handle)
        except (OSError, ValueError):
            return None

    def save_cache(self, cache):
        os.makedirs(os.path.dirname(CACHE_PATH), exist_ok=True)
        temporary = CACHE_PATH + ".%d" % os.getpid()
        with open(temporary, "w", encoding="utf-8") as handle:
            json.dump(cache, handle)
        os.replace(temporary, CACHE_PATH)

    def cached(self, key):
        cache = self.load_cache()
        if cache is None or key not in cache:
            # Only the first session ever, or the first after the cache was
            # removed, waits for the Agent here
            with self.turn:
                self.run_checked("start")
                self.ensure_upstream()
            cache = self.load_cache()
        return cache[key]

    # Lock and workspace

    def touch(self):
        """Mark the lock as used, and notice if another session took it over
        because it went unused too long."""
        if time.time() - self.touched_at < TOUCH_SECONDS:
            return
        result = self.run("touch")
        if result.returncode == 0:
            self.touched_at = time.time()
        elif result.returncode == 1:
            log("lost the lock to another session")
            self.holding = False
        # Anything else is a failed connection, so try again on the next call

    def acquire(self):
        """Take the lock, returning a message for the client if it's busy."""
        if self.holding:
            self.touch()
        if self.holding:
            return None
        # Anything but taken or busy is a failed connection, so try again
        for _ in range(3):
            result = self.run("lock")
            if result.returncode in (0, LOCK_BUSY):
                break
            time.sleep(2)
        if result.returncode == LOCK_BUSY:
            status = self.run("status").stdout.strip()
            return (
                "The Cinema 4D Agent is in use by another Claude session. Wait "
                "for your turn by running `rk-c4d-agent lock --wait 86400` as a "
                "background command, and retry this call once it exits. Do any "
                "other work in the meantime.\n\n" + status
            )
        if result.returncode != 0:
            raise RuntimeError(result.stderr.strip() or "`rk-c4d-agent lock` failed")
        self.holding = True
        self.check = "acquired"
        self.last_activity = time.time()
        self.touched_at = time.time()
        return None

    def documents(self):
        return self.tool("list_documents")["documents"]

    def is_ours(self, document):
        return document["path"] == self.folder and document["name"] == SAVE_NAME

    def keep_only(self, index):
        for document in sorted(self.documents(), key=lambda d: d["index"], reverse=True):
            if document["index"] != index:
                self.tool("close_document", {"index": document["index"], "force": True})

    def prepare(self):
        """Get the workspace ready for the next call, returning a message for
        the client when its handles are stale."""
        if self.check is None:
            return None
        self.run_checked("start")
        self.ensure_upstream()
        if self.folder is None:
            self.folder = self.run_checked("dir")
        agent_session = self.tool("ping")["session_id"]
        restarted = agent_session != self.agent_session
        if self.check == "suspect" and not restarted:
            self.check = None
            return None
        if self.check == "acquired" and not restarted:
            documents = self.documents()
            if len(documents) == 1 and self.is_ours(documents[0]):
                # Nobody else used the Agent since this session released it
                self.check = None
                return None
        # Start over with one empty document, then bring back the session's
        # own if it was saved
        self.keep_only(self.tool("new_document", {"activate": True})["index"])
        message = None
        if self.saved:
            self.tool("open_document", {"path": self.folder + "/" + SAVE_NAME})
            ours = [d for d in self.documents() if self.is_ours(d)]
            self.keep_only(ours[0]["index"])
            if self.used:
                message = (
                    "Your document left the Cinema 4D Agent since your last call, "
                    "because another Claude session used it or it restarted. It "
                    "was reopened from %s, as of when it was last saved. Every "
                    "handle from before is stale, so list the entities again, "
                    "then retry this call." % (self.folder + "/" + SAVE_NAME)
                )
        elif self.used:
            message = (
                "Your document left the Cinema 4D Agent since your last call, "
                "before it was ever saved, because the Agent restarted or "
                "another Claude session took over after this one went 10 "
                "minutes without using it. An empty document is open, and every "
                "handle from before is stale."
            )
        self.agent_session = agent_session
        self.check = None
        return message

    def stop_abandoned_render(self):
        """Stop a `start_render` job when its session exits, since nobody
        will collect it, and it would keep the next session from rendering.
        `stop_render` also stops the Render Queue, whose jobs can be meant to
        run for days, so it's left alone while the queue is rendering."""
        try:
            status = self.tool("get_render_status")
            if status.get("threaded_render", {}).get("running") and not status.get(
                "queue_rendering"
            ):
                self.tool("stop_render")
        except (ToolError, UpstreamError) as error:
            log("couldn't check for a render to stop: %s" % error)

    def release(self, exiting=False):
        with self.turn:
            if not self.holding:
                return
            if exiting and self.used and self.upstream_alive():
                self.stop_abandoned_render()
            if self.used and self.folder and self.upstream_alive():
                try:
                    self.tool(
                        "save_document",
                        {"path": self.folder + "/" + SAVE_NAME, "overwrite": True},
                    )
                    self.saved = True
                except (ToolError, UpstreamError) as error:
                    log("couldn't save the document before releasing the lock: %s" % error)
            self.run("unlock")
            self.holding = False

    def render_status(self):
        if not self.upstream_alive():
            return None
        try:
            return self.tool("get_render_status")
        except (ToolError, UpstreamError):
            return None

    def watch_idle(self):
        while True:
            time.sleep(15)
            with self.turn:
                if not self.holding:
                    continue
                idle = time.time() - self.last_activity >= IDLE_SECONDS
                if not idle and not self.pending:
                    continue
                status = self.render_status()
                # A render that finishes while its session isn't checking on
                # it is still copied back
                if status is not None:
                    for note in self.collect(status):
                        log(note)
                if not idle:
                    continue
                # A session checking on a long render doesn't count as idle,
                # since another session would close its document and couldn't
                # render anyway, so keep the lock and keep marking it as used
                if status is not None and (
                    status.get("rendering")
                    or status.get("queue_rendering")
                    or status.get("threaded_render", {}).get("running")
                ):
                    self.touch()
                    continue
                self.release()

    # Client requests

    def call_tool(self, message):
        request_id = message["id"]
        with self.turn:
            try:
                busy = self.acquire()
                if busy:
                    self.respond_text(request_id, busy)
                    return
                notice = self.prepare()
            except (RuntimeError, ToolError, UpstreamError) as error:
                self.check = self.check or "suspect"
                self.respond_text(request_id, "Couldn't get the Cinema 4D Agent ready: %s" % error)
                return
            if notice:
                self.respond_text(request_id, notice)
                return
            message = self.stamp_render_path(message)
            try:
                reply = self.exchange(message)
            except UpstreamError as error:
                self.check = "suspect"
                self.respond_text(request_id, str(error) + ", retry this call")
                return
            if "error" in reply:
                # Usually the Agent went away, so restart it now, and say so
                # in place of the bare connection error
                self.check = "suspect"
                try:
                    notice = self.prepare()
                except (RuntimeError, ToolError, UpstreamError) as error:
                    log("couldn't recover the Agent: %s" % error)
                    notice = None
                if notice:
                    self.respond_text(request_id, notice)
                    return
            self.used = True
            self.save_beside_render(message, reply)
            self.copy_back(message, reply)
            self.last_activity = time.time()
            self.write(reply)

    def render_paths(self, message):
        """The image path a `start_render` call writes, split into the path
        without its extension and the extension, or None for a call that
        writes no file."""
        params = message.get("params", {})
        arguments = params.get("arguments") or {}
        output_path = arguments.get("output_path")
        if (
            params.get("name") not in RENDER_TOOLS
            or not output_path
            or arguments.get("to_picture_viewer")
        ):
            return None
        base, extension = posixpath.splitext(output_path)
        # The tool appends `.png` to a path without an image extension
        if extension.lower() not in IMAGE_EXTENSIONS:
            return output_path, ".png"
        return base, extension

    def stamp_render_path(self, message):
        """Name a render's image `<name>-<epoch seconds>.<extension>`, the way
        `rk-c4d-render` names its renders (`output_name` in the Settings repo's
        `Apps/Cinema 4D/c4d_loader/protocol.py`), so successive renders never
        overwrite each other. A name that already ends in a timestamp is left
        alone."""
        paths = self.render_paths(message)
        if paths is None or re.search(r"-\d{9,}$", paths[0]):
            return message
        message = json.loads(json.dumps(message))
        message["params"]["arguments"]["output_path"] = "%s-%d%s" % (
            paths[0],
            int(time.time()),
            paths[1],
        )
        return message

    def save_beside_render(self, message, reply):
        """Save the scene beside a render's image, under the same name with
        `.c4d`, as `rk-c4d-render` does, so every image has the scene that
        made it. The render works from a snapshot taken when it started, so
        saving after it starts saves what's rendered."""
        result = reply.get("result") or {}
        paths = self.render_paths(message)
        if paths is None or result.get("isError"):
            return
        image_path = paths[0] + paths[1]
        scene_path = paths[0] + ".c4d"
        try:
            self.tool("save_document", {"path": scene_path, "overwrite": True})
            note = "Rendering to %s, and saved the scene beside it as %s." % (
                image_path,
                scene_path,
            )
        except (ToolError, UpstreamError) as error:
            note = "Rendering to %s, but couldn't save the scene beside it: %s" % (
                image_path,
                error,
            )
        if message["params"]["name"] == "start_render":
            self.pending[image_path] = scene_path
            note += " Both are copied into ./%s when the render finishes." % RENDERS_DIR
        else:
            note += " " + self.fetch(image_path, scene_path)
        add_note(result, note)

    def fetch(self, *paths):
        """Copy files from the Agent's Mac into the session's renders folder,
        returning a note saying where they went."""
        result = self.run("fetch", self.renders, *paths)
        names = ", ".join(
            "%s/%s" % (RENDERS_DIR, posixpath.basename(path)) for path in paths
        )
        if result.returncode != 0:
            return "Couldn't copy %s back: %s" % (names, result.stderr.strip())
        return "Copied %s into the working directory." % names

    def collect(self, status):
        """Copy back a `start_render` image and its scene once the render has
        finished, returning notes for the client."""
        render = status.get("threaded_render") or {}
        image_path = render.get("path")
        if image_path not in self.pending or render.get("running"):
            return []
        scene_path = self.pending.pop(image_path)
        if not render.get("file_written"):
            return ["The render of %s didn't write its file." % image_path]
        return [self.fetch(image_path, scene_path)]

    def copy_back(self, message, reply):
        """Copy back what a call finished: a render the session checked on,
        or a scene it saved."""
        result = reply.get("result") or {}
        if result.get("isError"):
            return
        name = message.get("params", {}).get("name")
        content = result.get("structuredContent") or {}
        if name == "get_render_status":
            for note in self.collect(content):
                add_note(result, note)
        elif name == "save_document" and content.get("path"):
            add_note(result, self.fetch(content["path"]))

    def handle(self, message):
        method = message.get("method")
        request_id = message.get("id")
        # Notifications need no answer, and the relay does its own handshake
        # with the Agent
        if method is None or request_id is None:
            return
        if method == "initialize":
            self.client_init = message.get("params")
            init = dict(self.cached("initialize"))
            init["instructions"] = init.get("instructions", "") + INSTRUCTIONS_NOTE
            self.respond(request_id, init)
        elif method == "ping":
            self.respond(request_id, {})
        elif method == "tools/list":
            self.respond(request_id, self.cached("tools"))
        elif method == "tools/call":
            self.call_tool(message)
        else:
            self.write(
                {
                    "jsonrpc": "2.0",
                    "id": request_id,
                    "error": {"code": -32601, "message": "method not found: %s" % method},
                }
            )

    def serve(self):
        threading.Thread(target=self.watch_idle, daemon=True).start()
        while True:
            line = sys.stdin.readline()
            if not line:
                return
            try:
                message = json.loads(line)
            except ValueError:
                continue
            try:
                self.handle(message)
            except Exception as error:
                log("failed to handle %s: %s" % (message.get("method"), error))
                if message.get("id") is not None:
                    self.write(
                        {
                            "jsonrpc": "2.0",
                            "id": message["id"],
                            "error": {"code": -32603, "message": str(error)},
                        }
                    )


def add_note(result, note):
    result.setdefault("content", []).append(
        {"type": "text", "text": "[rk-c4d-agent] " + note}
    )


def main(argv):
    if len(argv) != 1:
        log("usage: rk-c4d-agent-relay.py <path-to-rk-c4d-agent>")
        return 64
    relay = Relay(argv[0])
    # Exit through `finally` on a signal too, so the lock is released
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    signal.signal(signal.SIGHUP, lambda *_: sys.exit(129))
    try:
        relay.serve()
    finally:
        relay.release(exiting=True)
        if relay.upstream_alive():
            relay.upstream.terminate()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
