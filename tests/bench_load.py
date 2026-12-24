#!/usr/bin/env python3
"""伺服器負載量測。用法：GODOT=路徑 tests/bench_load.py [場數,場數…] [秒數] [伺服器原始碼資料夾…]

每一場都是手機（UDP）對瀏覽器（WebSocket），八隻角色輪流、四場有一場雙人換角，打完自動再開；
觀戰推送開著，另有 VIEWERS（預設 20）個觀眾分散看各場。UDP=1 改成全部走 UDP。
預設不限場數；設 NAIJIA_MAX_MATCHES 可以量超過上限時，已開打的場有沒有受影響。
給兩個以上的資料夾（例如改動前、改動後）時交錯量 ROUNDS（預設 1）輪，避免主機負載不同造成誤判。
會用到 27861-27864 埠。客戶端在同一台機器上跑，延遲數字包含客戶端自己的排程時間。"""
import json
import os
import selectors
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT", "godot")
COUNTS = [int(n) for n in (sys.argv[1] if len(sys.argv) > 1 else "1,20,50").split(",")]
SECONDS = int(sys.argv[2]) if len(sys.argv) > 2 else 12
SERVERS = [Path(p).resolve() for p in sys.argv[3:]] or [ROOT]
VIEWERS = int(os.environ.get("VIEWERS", "20"))
ROUNDS = int(os.environ.get("ROUNDS", "1"))
WS_PORT = 0 if os.environ.get("UDP") else 27864
PER_PROCESS = 10  # 一個量測程序扮演幾場
WORK = ROOT / "build/bench"


def cpu(pid):
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")


def rss(pid):
    for line in Path(f"/proc/{pid}/status").read_text().splitlines():
        if line.startswith("VmRSS"):
            return int(line.split()[1]) / 1024


def watch(matches, stop):
    """觀眾：平均分散看第 1～matches 場，一直收。"""
    sel, socks = selectors.DefaultSelector(), []
    for i in range(VIEWERS):
        s = socket.create_connection(("127.0.0.1", 27862))
        s.sendall(b"GET /events?match=%d HTTP/1.1\r\n\r\n" % (i % matches + 1))
        sel.register(s, selectors.EVENT_READ)
        socks.append(s)
    while not stop.is_set():
        for key, _ in sel.select(0.1):
            if not key.fileobj.recv(1 << 16):
                sel.unregister(key.fileobj)
    for s in socks:
        s.close()


def percentile(hist, total, q):
    seen = 0
    for k in sorted(hist):
        seen += hist[k]
        if seen >= total * q:
            return (k + 1) * 0.1
    return 0.0


def run(where, matches):
    (WORK / "go").unlink(missing_ok=True)
    quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
    log = open(WORK / "server.log", "w")
    env = dict(os.environ, NAIJIA_SPECTATE="127.0.0.1:27863", NAIJIA_DATA=str(WORK / "players.json"),
               NAIJIA_STATS="1", NAIJIA_MAX_MATCHES=os.environ.get("NAIJIA_MAX_MATCHES", "1000"))
    ws = ["--ws-port", str(WS_PORT), "--ws-bind", "127.0.0.1"] if WS_PORT else []
    server = subprocess.Popen([GODOT, "--headless", "--path", ".", "--", "--server", "--port", "27861"] + ws,
                              env=env, cwd=where, stdout=log, stderr=log)
    web = subprocess.Popen([sys.executable, "web/spectate.py"], cwd=where, env=dict(
        os.environ, SPECTATE_PORT="27862", SPECTATE_BIND="127.0.0.1", SPECTATE_FEED="127.0.0.1:27863",
        SPECTATE_PER_IP="1000", SPECTATE_MAX="1000"), **quiet)
    clients, stop, thread = [], threading.Event(), None
    try:
        time.sleep(1.5)
        idle = rss(server.pid)
        for first in range(0, matches, PER_PROCESS):
            clients.append(subprocess.Popen(
                [GODOT, "--headless", "--path", ".", "--script", "tests/bench_load.gd", "--", "27861", str(WS_PORT),
                 str(first), str(min(PER_PROCESS, matches - first)), str(SECONDS), str(WORK)],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, cwd=ROOT))
        ready = 0
        for c in clients:
            while not (line := c.stdout.readline()).startswith("BENCH ready"):
                if not line:
                    sys.exit("量測客戶端沒有開始")
            ready += int(line.split("fighting=")[1].split()[0])
        if VIEWERS:
            thread = threading.Thread(target=watch, args=(matches, stop))
            thread.start()
        (WORK / "go").touch()
        time.sleep(1)
        mark = len((WORK / "server.log").read_text().splitlines())
        start = cpu(server.pid), cpu(web.pid), time.monotonic()
        time.sleep(SECONDS - 2)
        span = time.monotonic() - start[2]
        used = [(cpu(p.pid) - s) / span * 100 for p, s in ((server, start[0]), (web, start[1]))]
        memory = rss(server.pid)
        hist, worst, ended = {}, 0.0, 0
        for c in clients:
            out = c.communicate(timeout=30)[0]
            r = json.loads(next(l for l in out.splitlines() if l.startswith("BENCH result"))[13:])
            for k, n in r["lat"].items():
                hist[int(k)] = hist.get(int(k), 0) + n
            worst, ended = max(worst, r["max"]), ended + r["ended"] // 2
        total = sum(hist.values())
        lines = (WORK / "server.log").read_text().splitlines()
        print(f"{where.name:9} {matches:3} 場（開打 {ready // 2}）: 伺服器 CPU {used[0]:5.1f}% 記憶體 {idle:.0f}→{memory:.0f} MB"
              f" | 轉發 p50={percentile(hist, total, .5):.1f} p95={percentile(hist, total, .95):.1f}"
              f" p99={percentile(hist, total, .99):.1f} max={worst:.1f} ms"
              f" 收到 {total / SECONDS / 120 / max(matches, 1) * 100:.0f}%"
              f" | 網頁 CPU {used[1]:.1f}% | 打完 {ended} 場 | 主機負載 {os.getloadavg()[0]:.1f}")
        stats = [json.loads(l[5:]) for l in lines[mark:] if l.startswith("load ")][:SECONDS - 2]
        if stats:
            n = len(stats)
            steps = max(1, sum(s["steps"] for s in stats))
            print(f"{'':9} 每步模擬 {sum(s['step_us'] for s in stats) / steps:.0f} us（最久 {max(s['step_max_us'] for s in stats)}）"
                  f"、每秒 {steps / n:.0f} 步 | 收 {sum(s['rx'] for s in stats) / n:.0f} 送 {sum(s['tx'] for s in stats) / n:.0f} 封包/秒"
                  f"，收 {sum(s['rx_kb'] for s in stats) / n:.0f} 送 {sum(s['tx_kb'] for s in stats) / n:.0f} KB/秒"
                  f" | 主迴圈最久一圈 {max(s['loop_max_ms'] for s in stats):.1f} ms")
        errors = [l for l in lines if "ERROR" in l]
        if errors:
            print(f"{'':9} 伺服器錯誤 {len(errors)} 行，例如 {errors[0]}")
        sys.stdout.flush()
    finally:
        stop.set()
        for p in clients + [server, web]:
            p.kill()
            p.wait()
        if thread:
            thread.join()
        log.close()


WORK.mkdir(parents=True, exist_ok=True)
for _ in range(ROUNDS):
    for count in COUNTS:
        for where in SERVERS:
            run(where, count)
