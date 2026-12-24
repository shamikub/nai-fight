#!/usr/bin/env python3
"""量測觀戰對對戰 UDP 的影響。用法：GODOT=路徑 tests/bench_spectate.py [秒數]
比較：不推送、有網頁沒觀眾、20 個觀眾、20 個完全不收資料的觀眾。會用到 27851-27853 埠。"""
import os
import selectors
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT", "godot")
SECONDS = int(sys.argv[1]) if len(sys.argv) > 1 else 30


def cpu(pid):
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")


def viewers(count, read, stop, stats):
    sel, socks = selectors.DefaultSelector(), []
    for _ in range(count):
        s = socket.socket()
        if not read:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4096)
        s.connect(("127.0.0.1", 27852))
        s.sendall(b"GET /events?match=1 HTTP/1.1\r\n\r\n")
        socks.append(s)
        if read:
            sel.register(s, selectors.EVENT_READ)
    while not stop.is_set():
        if not read:
            time.sleep(0.1)
            continue
        for key, _ in sel.select(0.1):
            stats[0] += len(key.fileobj.recv(65536))
    for s in socks:
        s.close()


def run(label, feed, count=0, read=True):
    env = dict(os.environ, NAIJIA_SPECTATE="127.0.0.1:27853" if feed else "off")
    quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL, "cwd": ROOT}
    server = subprocess.Popen([GODOT, "--headless", "--path", ".", "--", "--server", "--port", "27851"], env=env, **quiet)
    web = subprocess.Popen([sys.executable, "web/spectate.py"], env=dict(
        os.environ, SPECTATE_PORT="27852", SPECTATE_BIND="127.0.0.1", SPECTATE_FEED="127.0.0.1:27853",
        SPECTATE_PER_IP="100"), **quiet)
    stop, stats, thread = threading.Event(), [0], None
    try:
        time.sleep(1.5)
        bench = subprocess.Popen([GODOT, "--headless", "--path", ".", "--script", "tests/bench_spectate.gd",
                                  "--", "27851", str(SECONDS)], stdout=subprocess.PIPE, text=True, cwd=ROOT)
        time.sleep(3)
        if count:
            thread = threading.Thread(target=viewers, args=(count, read, stop, stats))
            thread.start()
        start = cpu(server.pid), cpu(web.pid), time.monotonic()
        time.sleep(SECONDS - 5)
        span = time.monotonic() - start[2]
        used = (cpu(server.pid) - start[0]) / span * 100, (cpu(web.pid) - start[1]) / span * 100
        out = bench.communicate(timeout=60)[0]
        result = next(line for line in out.splitlines() if line.startswith("BENCH"))
        print(f"{label}: {result[6:]} ms | CPU 遊戲 {used[0]:.1f}% 網頁 {used[1]:.1f}% | 觀眾收 {stats[0] / 1e6:.1f} MB")
    finally:
        stop.set()
        if thread:
            thread.join()
        server.kill()
        web.kill()
        server.wait()
        web.wait()


run("不推送        ", False)
run("推送、0 觀眾  ", True)
run("20 觀眾       ", True, 20)
run("20 觀眾不收   ", True, 20, False)
