#!/usr/bin/env python3
"""網頁觀戰伺服器：清單、觀看、結束、唯讀、人數上限、路徑、常數一致。
用法：test_spectate.py            自己開 web/spectate.py 做單元測試
      test_spectate.py watch 埠   連上已開著的伺服器，看完一場真的對戰（run.sh 用）"""
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
failures = 0


def check(ok, what):
    global failures
    print(("PASS " if ok else "FAIL ") + what)
    failures += 0 if ok else 1


def request(port, raw, timeout=5):
    s = socket.create_connection(("127.0.0.1", port), timeout)
    s.sendall(raw)
    return s


def get(port, path, method="GET"):
    s = request(port, f"{method} {path} HTTP/1.1\r\nHost: x\r\n\r\n".encode())
    data = b""
    while chunk := s.recv(65536):
        data += chunk
    s.close()
    head, _, body = data.partition(b"\r\n\r\n")
    return int(head.split()[1]), head.decode(), body


class Stream:
    def __init__(self, port, match=None):
        query = "" if match is None else f"?match={match}"
        self.sock = request(port, f"GET /events{query} HTTP/1.1\r\nHost: x\r\n\r\n".encode(), 60)
        self.file = self.sock.makefile("rb")
        while self.file.readline() not in (b"\r\n", b""):
            pass

    def event(self):
        name, data = None, None
        while True:
            line = self.file.readline().decode()
            if not line:
                return None, None
            if line.startswith("event: "):
                name = line[7:].strip()
            elif line.startswith("data: "):
                data = json.loads(line[6:])
            elif line == "\n" and name:
                return name, data

    def until(self, want):
        while True:
            name, data = self.event()
            if name is None or want(name, data):
                return name, data

    def close(self):
        self.file.close()
        self.sock.close()


def watch(port, duo=False, melee=False):
    for _ in range(50):  # 機器忙的時候網頁伺服器會晚一點才開好
        try:
            socket.create_connection(("127.0.0.1", port), 1).close()
            break
        except OSError:
            time.sleep(0.2)
    lobby = Stream(port)
    # 同時有別場在打時，大亂鬥看有電腦的那一場
    wanted = lambda d: [m for m in d if not melee or any("電腦" in n for n in m["names"])]
    _, matches = lobby.until(lambda n, d: n == "list" and wanted(d))
    match = wanted(matches)[0]
    check(all(match["names"]) and len(match["chars"]) == (3 if melee else 2), f"清單看得到對戰 {match['names']} {match['chars']}")
    viewer = Stream(port, match["id"])
    states, last, slots = 0, None, set()
    while True:
        name, data = viewer.event()
        if name not in ("state", "ping"):
            last = name, data
            break
        states += name == "state"
        if name == "state" and data["s"]["teams"]:
            slots.add(tuple(f["slot"] for f in data["s"]["f"]))
    check(states > 30, f"收到 {states} 個快照")
    if duo:
        check(matches[0]["duo"] and len(slots) > 1, f"雙人換角看得到換人 {sorted(slots)}")
        check({"bench_hp", "swap_cd", "down", "shot_by"} <= set(last[1]["s"]["f"][0]), "快照帶著隊友欄位")
    if melee:
        check(match["melee"] and len(match["names"]) == 3 and len(match["wins"]) == 3, "清單標出三人大亂鬥")
        check(any("電腦" in n for n in match["names"]) and {"foe", "by", "out", "gone"} <= set(last[1]["s"]["f"][2]), "看得到電腦和倒下的狀態")
    check(last[0] == "end" and (last[1]["s"]["winner"] == 0 or melee and last[1]["s"]["winner"] != -2), "收到結束與勝方")
    check(not set(last[1]["s"]["f"][0]) & {"prev", "buf", "age"}, "快照不含按鍵暫存")
    lobby.until(lambda n, d: n == "list" and all(m["id"] != match["id"] for m in d))
    check(True, "打完從清單移除")


def unit():
    def free(kind):
        with socket.socket(socket.AF_INET, kind) as s:
            s.bind(("127.0.0.1", 0))
            return s.getsockname()[1]

    port, feed = free(socket.SOCK_STREAM), free(socket.SOCK_DGRAM)
    env = dict(os.environ, SPECTATE_PORT=str(port), SPECTATE_BIND="127.0.0.1",
               SPECTATE_FEED=f"127.0.0.1:{feed}", SPECTATE_MAX="3", SPECTATE_PER_IP="3")
    server = subprocess.Popen([sys.executable, str(ROOT / "web/spectate.py")], env=env, stdout=subprocess.PIPE)
    udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    def send(message):
        udp.sendto(json.dumps(message, ensure_ascii=False).encode(), ("127.0.0.1", feed))

    fighter = {"wins": 0, "x": 360}
    state = {"m": 1, "names": ['<img src=x onerror=alert(1)>', "乙\r\n\r\nevent: x"], "stage": 0,
             "s": {"chars": ["xiao", "wa"], "teams": [], "round": 1, "f": [fighter, fighter]}}
    try:
        server.stdout.readline()
        for path, kind in [("/", "text/html"), ("/app.js", "javascript"), ("/style.css", "text/css"),
                           ("/moves.json", "json"), ("/assets/wa_side.png", "image/png"),
                           ("/assets/bg_reactor.jpg", "image/jpeg"), ("/assets/font.ttf", "font/ttf"),
                           ("/sprites.js", "javascript"), ("/effects.js", "javascript"), ("/items.js", "javascript"), ("/sound.js", "javascript"),
                           *[(f"/assets/{c}.{e}", k) for c in ("xiao", "wa", "dan", "shu", "ba", "shi", "gema", "dou")
                             for e, k in (("webp", "image/webp"), ("json", "json"))],
                           ("/assets/sfx/dou_ult.wav", "audio/wav"), ("/assets/sfx/common_ko.wav", "audio/wav"),
                           ("/assets/sfx/common_pickup.wav", "audio/wav"), ("/assets/icons/fist.svg", "image/svg+xml"),
                           ("/assets/music/hangar.ogg", "audio/ogg")]:
            status, head, body = get(port, path)
            check(status == 200 and kind in head and body, f"GET {path}")
        check("default-src 'self'" in get(port, "/")[1], "有 CSP")
        etag = re.search(r"ETag: (\S+)", get(port, "/assets/wa.webp")[1]).group(1)
        with request(port, f"GET /assets/wa.webp HTTP/1.1\r\nIf-None-Match: {etag}\r\n\r\n".encode()) as s:
            check(s.makefile("rb").read().startswith(b"HTTP/1.1 304"), "沒換過的檔案只回 304")
        for path in ["/../project.godot", "/assets/../../project.godot", "/%2e%2e/README.md",
                     "/spectate.py", "/data/moves/wa.json"]:
            check(get(port, path)[0] == 404, f"404 {path}")
        for method in ["POST", "PUT", "DELETE"]:
            check(get(port, "/events", method)[0] == 405, f"{method} 不接受")
        check(get(port, "/events?match=abc")[0] == 400, "壞的對戰編號")

        lobby = Stream(port)
        check(lobby.event() == ("list", []), "一開始清單是空的")
        udp.sendto(b"not json", ("127.0.0.1", feed))
        udp.sendto(b'{"m": 1}', ("127.0.0.1", feed))
        send(state)
        _, matches = lobby.until(lambda n, d: n == "list" and d)
        check(matches[0]["names"] == state["names"], "暱稱原樣放在 JSON 裡，沒有打亂事件分行")
        viewer = Stream(port, 1)
        check(viewer.event()[0] == "state", "加入就拿到目前畫面")
        viewer.sock.sendall(b'{"inputs": 255}\r\n' * 1000)  # 觀眾送東西：被丟掉
        send(state)
        check(viewer.event()[0] == "state", "觀眾送資料後照常推送")
        third = Stream(port, 99)
        check(third.event()[0] == "gone", "不存在的對戰")
        extra = Stream(port)
        check(extra.event()[0] == "full", "超過人數上限")
        extra.close()
        third.close()
        send(dict(state, end="", s=dict(state["s"], winner=0)))
        check(viewer.until(lambda n, d: n not in ("state", "ping"))[0] == "end", "結束事件")
        send(state)  # 晚到的舊快照
        _, matches = lobby.until(lambda n, d: n == "list" and not d)
        check(matches == [], "結束後不會被舊快照加回清單")
        send(dict(state, m=2))
        lobby.until(lambda n, d: n == "list" and d)
        lobby.until(lambda n, d: n == "list" and not d)
        check(True, "沒有更新的對戰會逾時移除")
        check(server.poll() is None, "伺服器還活著")
    finally:
        server.kill()
        server.wait()

    with tempfile.TemporaryDirectory() as folder:  # 換掉檔案不用重開伺服器；沒有圖集的角色回 404
        sys.path.insert(0, str(ROOT / "web"))
        import spectate
        art = Path(folder) / "new.webp"
        file = spectate.File(art, "image/webp")
        check(file.read() is None, "還沒有圖集檔案")
        art.write_bytes(b"old")
        old = file.read(), file.etag
        art.write_bytes(b"newer")
        check(old[0] == b"old" and file.read() == b"newer" and file.etag != old[1], "換掉圖集後送出新的檔案")

    sim = (ROOT / "scripts/sim.gd").read_text(encoding="utf-8")
    js = "".join((ROOT / "web" / f"{name}.js").read_text(encoding="utf-8") for name in ("app", "sprites", "effects", "items", "sound"))

    def value(text, name):
        found = re.search(rf"\b{name}(?: :=| =) ([0-9* A-Z_]+?)(?=[,;\n#])", text)
        expr = found.group(1).strip()
        for ref in re.findall(r"[A-Z_]{3,}", expr):
            expr = expr.replace(ref, str(value(text, ref)))
        return eval(expr, {"__builtins__": {}})

    for name in ["TICKS", "ROUND_TICKS", "DUO_TICKS", "SWAP_CD", "SWAP_TICKS", "MAX_HP", "METER_STOCK", "MAX_METER", "GUARD_MAX", "ITEM_PICK", "REACH_PERCENT", "REACH_MAX"]:
        check(value(sim, name) == value(js, name), f"常數 {name} 和 sim.gd 一致")
    check(value(sim, "ITEM_R") == value(js, "ITEM_R") * 100, "道具圈的半徑和 sim.gd 一致")
    held = [eval(re.search(r"\bITEM_TICKS(?: :=| =) \{(.+?)\}", text).group(1).replace("TICKS", "60").join(["dict(", ")"]).replace('"', "").replace(":", "="))
            for text in (sim, js)]
    check(held[0] == held[1], f"道具持續時間和 sim.gd 一致 {held}")
    item_fx = (ROOT / "scripts/item_fx.gd").read_text(encoding="utf-8")
    for name in ["AURA_BLINK", "EDGE_WIDTH"]:
        found = [re.search(rf"\b{name}(?: :=| =) ([0-9.]+)", text).group(1) for text in (item_fx, js)]
        check(found[0] == found[1], f"身上特效 {name} 和 item_fx.gd 一致 {found}")
    check("innerHTML" not in js, "頁面不用 innerHTML")

    # .dockerignore 先排除全部再放行：兩個映像要 COPY 的東西都要放得進建置內容
    allowed = [line[1:] for line in (ROOT / ".dockerignore").read_text(encoding="utf-8").split() if line.startswith("!")]
    for dockerfile in ["server/Dockerfile", "web/Dockerfile"]:
        lines = (ROOT / dockerfile).read_text(encoding="utf-8").splitlines()
        sources = [s for line in lines if line.startswith("COPY ") for s in line.split()[1:-1]]
        missing = [s for s in sources if not (ROOT / s).exists() or not any(s == a or s.startswith(a + "/") for a in allowed)]
        check(not missing, f"{dockerfile} 要複製的檔案都在建置內容裡 {missing}")


if __name__ == "__main__":
    if sys.argv[1:2] == ["watch"]:
        watch(int(sys.argv[2]), sys.argv[3:] == ["duo"], sys.argv[3:] == ["melee"])
    else:
        unit()
    print("spectate test " + ("FAILED" if failures else "OK"))
    sys.exit(1 if failures else 0)
