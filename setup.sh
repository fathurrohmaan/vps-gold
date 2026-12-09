#!/bin/bash
export DEBIAN_FRONTEND=noninteractive

if [ "${EUID}" -ne 0 ]; then
    echo "Jalankan skrip ini sebagai root."
    exit 1
fi

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== Memasang paket inti ==="
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    nginx haproxy dropbear curl wget unzip socat jq net-tools openssl lolcat vnstat

echo "=== Menyiapkan direktori & domain ==="
mkdir -p /etc/xray /var/log/xray /etc/nginx/conf.d /var/www/html /var/lib
chmod -R 777 /var/log/xray
touch /var/log/xray/access.log /var/log/xray/error.log
chmod 666 /var/log/xray/*.log

read -rp "Masukkan nama/hostname (tanpa spasi): " -e host_name
[ -n "$host_name" ] && echo "$host_name" > /etc/hostname && hostname "$host_name"

read -rp "Masukkan domain VPS ini: " -e domain_vps
[ -z "$domain_vps" ] && domain_vps="localhost"
echo "$domain_vps" > /etc/xray/domain
echo "$domain_vps" > /root/domain
echo "IP=$domain_vps" > /var/lib/ipvps.conf

MYIP=$(curl -sS ipv4.icanhazip.com || hostname -I | awk '{print $1}')
echo "$MYIP" > /etc/myipvps

echo "=== Menyiapkan sertifikat SSL ==="
if [ ! -s /etc/xray/xray.crt ] || [ ! -s /etc/xray/xray.key ]; then
    openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
        -keyout /etc/xray/xray.key -out /etc/xray/xray.crt \
        -subj "/CN=${domain_vps}" >/dev/null 2>&1 || true
fi
chmod 644 /etc/xray/xray.crt
chmod 600 /etc/xray/xray.key

echo "=== Memasang konfigurasi & skrip ==="
[ -d "$SRC_DIR/bin" ] && cp -rf "$SRC_DIR/bin/"* /usr/local/sbin/ && chmod +x /usr/local/sbin/*
[ -d "$SRC_DIR/systemd" ] && cp -rf "$SRC_DIR/systemd/"*.service /etc/systemd/system/ 2>/dev/null || true

if [ -f "$SRC_DIR/etc_haproxy/haproxy.cfg" ]; then
    mkdir -p /etc/haproxy
    cp -f "$SRC_DIR/etc_haproxy/haproxy.cfg" /etc/haproxy/haproxy.cfg
fi

if [ -f "$SRC_DIR/etc_nginx/nginx.conf" ]; then
    cp -f "$SRC_DIR/etc_nginx/nginx.conf" /etc/nginx/nginx.conf
fi
if [ -d "$SRC_DIR/etc_nginx/conf.d" ]; then
    cp -rf "$SRC_DIR/etc_nginx/conf.d/"* /etc/nginx/conf.d/ 2>/dev/null || true
fi

if [ ! -s /etc/xray/config.json ]; then
    UUID_DEF=$(cat /proc/sys/kernel/random/uuid)
    cat > /etc/xray/config.json << JSONEOF
{
  "log": {
    "access": "/var/log/xray/access.log",
    "error": "/var/log/xray/error.log",
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "port": 10000,
      "listen": "127.0.0.1",
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${UUID_DEF}"
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "wsSettings": {
          "path": "/vless"
        }
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom"
    }
  ]
}
JSONEOF
fi
chmod 644 /etc/xray/config.json
[ -f /usr/local/etc/xray/config.json ] && chmod 644 /usr/local/etc/xray/config.json

systemctl daemon-reload
for svc in ssh dropbear nginx haproxy xray ws ws-ovpn badvpn1 badvpn2 badvpn3 udp-custom; do
    systemctl enable "$svc" >/dev/null 2>&1 || true
    systemctl restart "$svc" >/dev/null 2>&1 || true
done

echo "=== Selesai! Ketik 'menu' untuk membuka panel ==="


systemctl enable --now vnstat >/dev/null 2>&1 || true
mkdir -p /opt /root/.config
[ -s /opt/.ver ] || echo "1.6" > /opt/.ver
touch /root/.bashrc
sed -i '/\[\[ \$- == \*i\* \]\] && menu/d; /\/root\/repo_baru\/bin\/welcome/d' /root/.bashrc
echo '/root/repo_baru/bin/welcome' >> /root/.bashrc
