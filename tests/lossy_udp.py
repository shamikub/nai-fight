#!/usr/bin/env python3
"""測試用的爛網路：UDP 中繼，雙向加上延遲、抖動、掉包。
用法：lossy_udp.py 監聽埠 伺服器埠 單程延遲ms 抖動ms 掉包率 [幾秒後斷網 斷幾秒]
斷網的時間從收到第一個封包起算。"""
import heapq, random, select, socket, sys, time

listen, server = int(sys.argv[1]), ("127.0.0.1", int(sys.argv[2]))
delay, jitter, loss = float(sys.argv[3]) / 1000, float(sys.argv[4]) / 1000, float(sys.argv[5])
rng = random.Random(1)
front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
front.bind(("127.0.0.1", listen))
up, down, queue, serial = {}, {}, [], 0  # 客戶端位址 -> 對伺服器的 socket，及反向
cut_at, cut_for = (float(a) for a in sys.argv[6:8]) if len(sys.argv) > 7 else (0.0, 0.0)
first = None

while True:
    wait = max(0.0, queue[0][0] - time.monotonic()) if queue else None
    for s in select.select([front, *down], [], [], wait)[0]:
        data, addr = s.recvfrom(65535)
        if s is front:
            if addr not in up:
                up[addr] = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                down[up[addr]] = addr
            out, to = up[addr], server
        else:
            out, to = front, down[s]
        first = first or time.monotonic()
        cut = cut_at <= time.monotonic() - first < cut_at + cut_for
        if not cut and rng.random() >= loss:
            serial += 1
            heapq.heappush(queue, (time.monotonic() + delay + rng.random() * jitter, serial, out, data, to))
    while queue and queue[0][0] <= time.monotonic():
        _, _, out, data, to = heapq.heappop(queue)
        out.sendto(data, to)
