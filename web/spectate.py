#!/usr/bin/env python3
"""網頁觀戰伺服器（只用 Python 標準函式庫）。

遊戲伺服器用 UDP 單向送來快照（scripts/spectate_feed.gd）；這裡提供網頁和圖檔，
並用 Server-Sent Events 把快照推給瀏覽器。唯讀：不會送任何東西回遊戲伺服器，
瀏覽器除了 HTTP 請求那幾行之外送來的資料一律丟掉。

環境變數：
  SPECTATE_PORT    網頁 TCP 埠（預設 7778）
  SPECTATE_BIND    網頁綁定位址（預設 0.0.0.0）
  SPECTATE_FEED    接收快照的 UDP「位址:埠」（預設 127.0.0.1:7779，不要對外開放）
  SPECTATE_MAX     同時觀看的連線上限（預設 50）
  SPECTATE_PER_IP  同一個 IP 的上限（預設 8）
"""
import asyncio
import hashlib
import json
import os
import re
import sys
import time
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

WEB = Path(__file__).resolve().parent
ROOT = WEB.parent
MAX_MATCHES = 64          # 遊戲伺服器最多 64 人，這個數字用不完
STALE_SECONDS = 3.0       # 這麼久沒收到快照就當作比賽沒了（例如結束封包掉了）
MAX_BUFFERED = 64 * 1024  # 觀眾收得太慢：超過就跳過畫面
STUCK_SECONDS = 15.0      # 一直收不動就斷線
MAX_HEADER = 8 * 1024
CHARS = ("xiao", "wa", "dan", "shu", "ba", "shi", "gema", "dou")
STAGES = ("bg_hangar", "bg_reactor", "bg_rooftop", "bg_datacenter", "bg_orbital", "bg_milkplant")
TRACKS = ("hangar", "reactor", "rooftop")  # 場景音樂只有三首，和 scripts/music.gd 一樣輪著用
FX = ("hit_light", "hit_heavy", "block_spark", "guard_break", "dust", "ko_flash",
      *(f"{c}_fx{k}" for c in CHARS for k in range(1, 4 if c in ("shi", "dou") else 3)))
VOICES = ("swing_l", "swing_h", "hit_l", "hit_h", "hurt", "cast", "ult", "win", "lose")
COMMON = ("block", "jump", "charge", "ko", "go", "item", "pickup")
ITEM_ART = ("range", "power", "invincible", "beam", "aura_range", "aura_power", "aura_invincible")
CHUNK = 64 * 1024
SLOW_SECONDS = 30         # 下載檔案時，這麼久收不完一塊就斷線
SECURITY = ("X-Content-Type-Options: nosniff\r\n"
            "Content-Security-Policy: default-src 'self'; frame-ancestors 'none'\r\n"
            "Referrer-Policy: no-referrer\r\n")


class File:
    """記住檔案內容；檔案換掉（時間或大小變了）就重讀，不用重開伺服器。"""

    def __init__(self, path, kind):
        self.path, self.kind = path, kind
        self.stamp, self.body, self.etag = None, None, ""

    def read(self):
        """回傳內容；沒有這個檔案就是 None（例如還沒做圖集的角色）。"""
        try:
            info = self.path.stat()
            stamp = info.st_mtime_ns, info.st_size
            if stamp != self.stamp:
                self.body = self.path.read_bytes()
                self.etag = f'"{hashlib.sha256(self.body).hexdigest()[:20]}"'
                self.stamp = stamp
        except OSError:
            self.stamp = self.body = None
        return self.body


def load_files():
    """只服務這張表裡的檔案，請求路徑不會拿去拼檔案路徑。"""
    files = {
        "/": (WEB / "index.html", "text/html; charset=utf-8"),
        "/style.css": (WEB / "style.css", "text/css; charset=utf-8"),
    }
    for script in ("app", "sprites", "effects", "items", "sound"):
        files[f"/{script}.js"] = (WEB / f"{script}.js", "text/javascript; charset=utf-8")
    for c in CHARS:
        files[f"/assets/{c}.webp"] = (ROOT / "assets/chars" / f"{c}.webp", "image/webp")
        files[f"/assets/{c}.json"] = (ROOT / "assets/chars" / f"{c}.json", "application/json")
        for kind in VOICES:
            files[f"/assets/sfx/{c}_{kind}.wav"] = (ROOT / "assets/audio/sfx" / f"{c}_{kind}.wav", "audio/wav")
        for view in ("side", "front"):
            files[f"/assets/{c}_{view}.png"] = (ROOT / "assets/chars" / f"{c}_{view}.png", "image/png")
    files["/assets/font.ttf"] = (ROOT / "assets/fonts/NotoSansTC-game.ttf", "font/ttf")
    for s in STAGES:
        files[f"/assets/{s}.jpg"] = (ROOT / "assets/stages" / f"{s}.jpg", "image/jpeg")
    for track in TRACKS:
        files[f"/assets/music/{track}.ogg"] = (ROOT / "assets/audio/music" / f"{track}.ogg", "audio/ogg")
    for name in FX:
        files[f"/assets/fx/{name}.png"] = (ROOT / "assets/fx" / f"{name}.png", "image/png")
    for c in CHARS:
        files[f"/assets/fx/ult_{c}.jpg"] = (ROOT / "assets/fx" / f"ult_{c}.jpg", "image/jpeg")
    for name in ITEM_ART:  # 還沒有圖就是 404，網頁改用程式畫
        files[f"/assets/items/{name}.png"] = (ROOT / "assets/items" / f"{name}.png", "image/png")
    files["/assets/icons/fist.svg"] = (ROOT / "assets/icons/fist.svg", "image/svg+xml")
    for key in COMMON:
        files[f"/assets/sfx/common_{key}.wav"] = (WEB / "sfx" / f"common_{key}.wav", "audio/wav")
    out = {path: File(file, kind) for path, (file, kind) in files.items()}  # 內容等有人要才讀，啟動才快
    moves = {}
    for c in CHARS:
        data = json.loads((ROOT / "data/moves" / f"{c}.json").read_text(encoding="utf-8"))
        moves[c] = {m["id"]: m for m in data["moves"]}
    return out, json.dumps(moves, ensure_ascii=False).encode()


class Viewer:
    def __init__(self, writer, match):
        self.writer = writer
        self.match = match  # None = 看清單
        self.stuck_since = None

    def send(self, event, data, droppable=False):
        transport = self.writer.transport
        if transport.is_closing():
            return
        if transport.get_write_buffer_size() > MAX_BUFFERED:
            now = time.monotonic()
            self.stuck_since = self.stuck_since or now
            if now - self.stuck_since > STUCK_SECONDS:
                transport.abort()
                return
            if droppable:
                return
        else:
            self.stuck_since = None
        self.writer.write(f"event: {event}\ndata: {data}\n\n".encode())


class Hub(asyncio.DatagramProtocol):
    def __init__(self, max_viewers, per_ip):
        self.files, self.moves = load_files()
        self.max_viewers = max_viewers
        self.per_ip = per_ip
        self.max_connections = max_viewers * 4
        self.connections = 0
        self.matches = {}    # id -> {"seen", "data"(最新快照的 JSON 字串), "info"}
        self.ended = {}      # id -> 時間；擋掉結束之後才到的舊快照
        self.viewers = set()
        self.ips = {}
        self.last_list = ""

    # ---- 遊戲伺服器送來的快照 ----

    def datagram_received(self, packet, addr):
        try:
            text = packet.decode("utf-8")
            msg = json.loads(text)
            match = int(msg["m"])
            s = msg["s"]
            info = {"id": match, "names": [str(n) for n in msg["names"][:3]], "chars": s["chars"],
                    "round": s["round"], "wins": [f["wins"] for f in s["f"]], "duo": bool(s.get("teams")), "melee": len(s["f"]) > 2,
                    "paused": bool(msg.get("hold", [0])[0])}
        except (ValueError, KeyError, TypeError, UnicodeError):
            return
        if "\n" in text or "\r" in text:  # 會打亂 SSE 的分行
            return
        if "end" in msg:
            if self.matches.pop(match, None) is not None:
                self.ended[match] = time.monotonic()
                for v in self.viewers:
                    if v.match == match:
                        v.send("end", text)
                self.push_list()
            return
        if match in self.ended or (match not in self.matches and len(self.matches) >= MAX_MATCHES):
            return
        self.matches[match] = {"seen": time.monotonic(), "data": text, "info": info}
        for v in self.viewers:
            if v.match == match:
                v.send("state", text, droppable=True)

    def list_json(self):
        return json.dumps([m["info"] for _, m in sorted(self.matches.items())], ensure_ascii=False)

    def push_list(self):
        data = self.list_json()
        if data != self.last_list:
            self.last_list = data
            for v in self.viewers:
                if v.match is None:
                    v.send("list", data)

    async def housekeeping(self):
        ticks = 0
        while True:
            await asyncio.sleep(0.5)
            ticks += 1
            now = time.monotonic()
            for match in [k for k, m in self.matches.items() if now - m["seen"] > STALE_SECONDS]:
                del self.matches[match]
                for v in self.viewers:
                    if v.match == match:
                        v.send("gone", "{}")
            # 遊戲伺服器重開後編號從 1 起算，結束紀錄不能留太久
            self.ended = {k: t for k, t in self.ended.items() if now - t < STALE_SECONDS}
            self.push_list()
            if ticks % 20 == 0:
                for v in list(self.viewers):
                    v.send("ping", "{}")

    # ---- HTTP ----

    async def handle(self, reader, writer):
        if self.connections >= self.max_connections:
            writer.transport.abort()
            return
        self.connections += 1
        try:
            await self.serve(reader, writer)
        except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError,
                ConnectionError, ValueError):
            pass
        finally:
            self.connections -= 1
            writer.close()
            try:
                await asyncio.wait_for(writer.wait_closed(), 30)
            except (asyncio.TimeoutError, ConnectionError):
                writer.transport.abort()

    async def serve(self, reader, writer):
        head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 5)
        line = head.split(b"\r\n", 1)[0].decode("latin-1")
        found = re.fullmatch(r"([A-Z]+) (\S+) HTTP/1\.[01]", line)
        if not found:
            return self.reply(writer, "400 Bad Request")
        method, target = found.groups()
        if method not in ("GET", "HEAD"):
            return self.reply(writer, "405 Method Not Allowed", extra="Allow: GET, HEAD\r\n")
        url = urlsplit(target)
        if url.path == "/events":
            if method == "GET":
                await self.stream(reader, writer, parse_qs(url.query).get("match", [None])[0])
            return
        if url.path == "/moves.json":
            return self.reply(writer, "200 OK", self.moves, "application/json", "Cache-Control: no-cache\r\n", method == "HEAD")
        file = self.files.get(url.path)
        body = file.read() if file else None
        if body is None:
            return self.reply(writer, "404 Not Found")
        # 每次都問一下有沒有換，沒換只回 304：換了圖或聲音，重新整理就看得到
        extra = f"Cache-Control: no-cache\r\nETag: {file.etag}\r\n"
        asked = re.search(rb"\r\nif-none-match:([^\r]*)", head, re.I)
        if asked and file.etag.encode() in asked.group(1):
            return self.reply(writer, "304 Not Modified", b"", file.kind, extra, True)
        self.reply(writer, "200 OK", body, file.kind, extra, True)
        if method == "GET":  # 分段送：網路慢的人只要還在收就不會被切斷，也不會整份堆在記憶體
            for at in range(0, len(body), CHUNK):
                writer.write(body[at:at + CHUNK])
                await asyncio.wait_for(writer.drain(), SLOW_SECONDS)

    def reply(self, writer, status, body=b"", kind="text/plain", extra="", head_only=False):
        length = "" if status.startswith("304") else f"Content-Length: {len(body)}\r\n"
        writer.write((f"HTTP/1.1 {status}\r\nContent-Type: {kind}\r\n{length}"
                      f"{SECURITY}{extra}Connection: close\r\n\r\n").encode("latin-1"))
        if not head_only:
            writer.write(body)

    async def stream(self, reader, writer, match):
        if match is not None:
            if not re.fullmatch(r"[0-9]{1,9}", match):
                return self.reply(writer, "400 Bad Request")
            match = int(match)
        ip = (writer.get_extra_info("peername") or ("?",))[0]
        full = len(self.viewers) >= self.max_viewers or self.ips.get(ip, 0) >= self.per_ip
        writer.write((f"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\n"
                      f"Cache-Control: no-store\r\nX-Accel-Buffering: no\r\n{SECURITY}"
                      f"Connection: close\r\n\r\n").encode())
        viewer = Viewer(writer, match)
        if full:  # EventSource 看不到 HTTP 狀態碼，所以用事件告訴頁面
            viewer.send("full", "{}")
            return
        self.viewers.add(viewer)
        self.ips[ip] = self.ips.get(ip, 0) + 1
        try:
            writer.write(b"retry: 3000\n\n")
            if match is None:
                viewer.send("list", self.list_json())
            elif match in self.matches:
                viewer.send("state", self.matches[match]["data"])
            else:
                viewer.send("gone", "{}")
            while await reader.read(1024):  # 只為了知道對方何時離開；內容丟掉
                await asyncio.sleep(0.2)    # 灌資料進來也只會被慢慢讀掉
        finally:
            self.viewers.discard(viewer)
            self.ips[ip] -= 1
            if not self.ips[ip]:
                del self.ips[ip]


async def main():
    port = int(os.environ.get("SPECTATE_PORT", "7778"))
    bind = os.environ.get("SPECTATE_BIND", "0.0.0.0")
    feed_host, feed_port = os.environ.get("SPECTATE_FEED", "127.0.0.1:7779").rsplit(":", 1)
    hub = Hub(int(os.environ.get("SPECTATE_MAX", "50")), int(os.environ.get("SPECTATE_PER_IP", "8")))
    loop = asyncio.get_running_loop()
    await loop.create_datagram_endpoint(lambda: hub, local_addr=(feed_host, int(feed_port)))
    server = await asyncio.start_server(hub.handle, bind, port, limit=MAX_HEADER)
    print(f"spectate: http://{bind}:{port}  feed udp {feed_host}:{feed_port}", flush=True)
    async with server:
        await asyncio.gather(server.serve_forever(), hub.housekeeping())


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        sys.exit(0)
