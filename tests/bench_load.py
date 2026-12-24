#!/usr/bin/env python3
"""伺服器負載量測。用法：GODOT=路徑 tests/bench_load.py [場數] [秒數]
分別量「不推送觀戰」和「推送到網頁（沒有觀眾）」。會用到 27861-27864 埠。
環境變數 WS=1：伺服器同時開 WebSocket（量的仍是走 UDP 的手機）。
客戶端也在同一台機器上跑，延遲數字包含客戶端自己的排程時間。"""
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT", "godot")
MATCHES = int(sys.argv[1]) if len(sys.argv) > 1 else 20
SECONDS = int(sys.argv[2]) if len(sys.argv) > 2 else 40


def cpu(pid):
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")


def rss(pid):
    for line in Path(f"/proc/{pid}/status").read_text().splitlines():
        if line.startswith("VmRSS"):
            return int(line.split()[1]) / 1024


def run(label, feed):
    env = dict(os.environ, NAIJIA_SPECTATE="127.0.0.1:27863" if feed else "off", NAIJIA_DATA=str(ROOT / "build/bench_players.json"))
    quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL, "cwd": ROOT}
    server = subprocess.Popen([GODOT, "--headless", "--path", ".", "--", "--server", "--port", "27861"]
                              + (["--ws-port", "27864", "--ws-bind", "127.0.0.1"] if os.environ.get("WS") else []), env=env, **quiet)
    web = subprocess.Popen([sys.executable, "web/spectate.py"], env=dict(
        os.environ, SPECTATE_PORT="27862", SPECTATE_BIND="127.0.0.1", SPECTATE_FEED="127.0.0.1:27863"), **quiet)
    try:
        time.sleep(1.5)
        idle = rss(server.pid)
        bench = subprocess.Popen([GODOT, "--headless", "--path", ".", "--script", "tests/bench_load.gd",
                                  "--", "27861", str(SECONDS), str(MATCHES)], stdout=subprocess.PIPE, text=True, cwd=ROOT)
        while "BENCH start" not in (line := bench.stdout.readline()):
            if line.startswith("BENCH"):
                print(line.rstrip(), flush=True)
            if not line:
                sys.exit("量測客戶端沒有開始")
        start = cpu(server.pid), cpu(web.pid), time.monotonic()
        time.sleep(SECONDS - 2)
        span = time.monotonic() - start[2]
        used = (cpu(server.pid) - start[0]) / span * 100, (cpu(web.pid) - start[1]) / span * 100
        memory = rss(server.pid)
        out = bench.communicate(timeout=60)[0]
        result = next(line for line in out.splitlines() if line.startswith("BENCH n="))
        print(f"{label} {MATCHES} 場: {result[6:]} ms | 遊戲伺服器 CPU {used[0]:.1f}% 記憶體 {idle:.0f}→{memory:.0f} MB"
              f" | 網頁 CPU {used[1]:.1f}%", flush=True)
    finally:
        server.kill()
        web.kill()
        server.wait()
        web.wait()


run("不推送  ", False)
run("推送網頁", True)
