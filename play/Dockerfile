# 網頁版可玩：第一階段用 Godot 匯出網頁，第二階段用 Caddy 提供 HTTPS 和 /ws 轉發。
FROM debian:13-slim AS export
ARG GODOT=4.8-stable
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 brotli
# 匯出範本是官方的整包（約 1.3 GB），核對 SHA512 後只留網頁那一個
RUN mkdir /dl && cd /dl \
 && base=https://github.com/godotengine/godot/releases/download/$GODOT \
 && curl -sSLf --retry 3 -O $base/SHA512-SUMS.txt \
 && for f in Godot_v${GODOT}_linux.x86_64.zip Godot_v${GODOT}_export_templates.tpz; do \
      curl -sSLf --retry 3 -O $base/$f && grep " $f\$" SHA512-SUMS.txt | sha512sum -c || exit 1; \
    done \
 && unzip -q Godot_v${GODOT}_linux.x86_64.zip && mv Godot_v${GODOT}_linux.x86_64 /usr/local/bin/godot \
 && dir=/root/.local/share/godot/export_templates/$(echo $GODOT | tr - .) \
 && mkdir -p $dir && unzip -qj Godot_v${GODOT}_export_templates.tpz templates/web_nothreads_release.zip templates/version.txt -d $dir \
 && rm -rf /dl
WORKDIR /game
COPY project.godot main.tscn export_presets.cfg ./
COPY scripts scripts
COPY data data
COPY assets assets
RUN godot --headless --path . --import >/dev/null 2>&1; mkdir -p /out \
 && godot --headless --path . --export-release Web /out/index.html \
 && test -s /out/index.wasm && test -s /out/index.pck \
 && cd /out && for f in index.wasm index.pck index.js; do gzip -9k $f && brotli -q 9 -k $f; done

FROM caddy:2.11-alpine
RUN apk add --no-cache openssl
COPY play/Caddyfile play/entry.sh /etc/caddy/
COPY --from=export /out /srv
ENV NAIJIA_WS=server:7780
EXPOSE 443/tcp
CMD ["sh", "/etc/caddy/entry.sh"]
