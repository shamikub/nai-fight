#!/bin/sh
# 依序選一種憑證，都由 Caddy 提供同一份網頁：
#   1. /certs/fullchain.pem 和 /certs/privkey.pem：使用者自己的憑證
#   2. NAIJIA_DOMAIN：自動向 Let's Encrypt 申請和續期（網域要指到這台，外面要連得到 443）
#   3. 都沒有：自簽憑證。存在 /data，重開不會換，瀏覽器按過一次「繼續」就記住了
set -eu
if [ -f /certs/fullchain.pem ] && [ -f /certs/privkey.pem ]; then
	echo "play: 使用 certs/ 裡的憑證"
	export NAIJIA_SITE=":443" NAIJIA_TLS="tls /certs/fullchain.pem /certs/privkey.pem"
elif [ -n "${NAIJIA_DOMAIN:-}" ]; then
	echo "play: 自動申請 $NAIJIA_DOMAIN 的憑證"
	export NAIJIA_SITE="$NAIJIA_DOMAIN" NAIJIA_TLS=""
else
	echo "play: 使用自簽憑證，瀏覽器會跳不安全警告"
	dir=/data/self-signed
	if [ ! -f $dir/cert.pem ]; then
		mkdir -p $dir
		openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 3650 \
			-subj "/CN=naijia-battle" -addext "subjectAltName=DNS:naijia-battle,DNS:localhost,IP:127.0.0.1" \
			-keyout $dir/key.tmp -out $dir/cert.tmp 2>/dev/null
		mv $dir/key.tmp $dir/key.pem
		mv $dir/cert.tmp $dir/cert.pem
	fi
	export NAIJIA_SITE=":443" NAIJIA_TLS="tls $dir/cert.pem $dir/key.pem"
fi
exec caddy run --config /etc/caddy/Caddyfile --adapter caddyfile
