FROM debian:13-slim
ARG GODOT=4.8-stable
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
 && cd /tmp \
 && curl -sSLfO https://github.com/godotengine/godot/releases/download/$GODOT/Godot_v${GODOT}_linux.x86_64.zip \
 && curl -sSLfO https://github.com/godotengine/godot/releases/download/$GODOT/SHA512-SUMS.txt \
 && grep " Godot_v${GODOT}_linux.x86_64.zip\$" SHA512-SUMS.txt | sha512sum -c \
 && unzip Godot_v${GODOT}_linux.x86_64.zip \
 && mv Godot_v${GODOT}_linux.x86_64 /usr/local/bin/godot \
 && rm -rf /tmp/*
WORKDIR /game
COPY project.godot main.tscn ./
COPY scripts scripts
COPY data data
# 專案設定會載入啟動圖，缺了會印錯誤
COPY assets/app/splash.png assets/app/
RUN useradd -m game && mkdir /data && chown game /data
USER game
ENV NAIJIA_DATA=/data/players.json
# 7780 是給瀏覽器的 WebSocket（沒有加密），只讓 play/ 的 HTTPS 代理連，不要對外開
EXPOSE 7777/udp 7780/tcp
CMD ["godot", "--headless", "--path", "/game", "--", "--server", "--ws-port", "7780"]
