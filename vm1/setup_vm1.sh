#!/usr/bin/env bash
#
# VM1 - Prometheus + Alertmanager + node-exporter + blackbox-exporter
# Run as root (or sudo). Replace placeholder IPs before running.
#
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

VM1_IP="${VM1_IP:-REPLACE_WITH_VM1_IP}"
VM2_IP="${VM2_IP:-REPLACE_WITH_VM2_IP}"
VM3_IP="${VM3_IP:-REPLACE_WITH_VM3_IP}"

echo "==> [VM1] Updating system..."
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    curl wget gnupg tar adduser

echo "==> [VM1] Creating system users..."
id -u prometheus >/dev/null 2>&1 || useradd -rs /bin/false prometheus
id -u alertmanager >/dev/null 2>&1 || useradd -rs /bin/false alertmanager
id -u node_exporter >/dev/null 2>&1 || useradd -rs /bin/false node_exporter
id -u blackbox_exporter >/dev/null 2>&1 || useradd -rs /bin/false blackbox_exporter

echo "==> [VM1] Installing Prometheus..."
PROM_VER="2.53.3"
wget -q https://github.com/prometheus/prometheus/releases/download/v${PROM_VER}/prometheus-${PROM_VER}.linux-amd64.tar.gz
tar xzf prometheus-${PROM_VER}.linux-amd64.tar.gz
cp prometheus-${PROM_VER}.linux-amd64/prometheus /usr/local/bin/
cp prometheus-${PROM_VER}.linux-amd64/promtool /usr/local/bin/
chown prometheus:prometheus /usr/local/bin/prometheus /usr/local/bin/promtool

mkdir -p /etc/prometheus /var/lib/prometheus
cp ${REPO_DIR}/vm1/prometheus.yml /etc/prometheus/prometheus.yml
cp ${REPO_DIR}/vm1/alert_rules.yml /etc/prometheus/alert_rules.yml
# Substitute real IPs into configs
sed -i "s/VM1/${VM1_IP}/g; s/VM2/${VM2_IP}/g; s/VM3/${VM3_IP}/g" /etc/prometheus/prometheus.yml
chown -R prometheus:prometheus /etc/prometheus /var/lib/prometheus

cat > /etc/systemd/system/prometheus.service <<'EOF'
[Unit]
Description=Prometheus
After=network.target

[Service]
User=prometheus
Group=prometheus
Type=simple
ExecStart=/usr/local/bin/prometheus \
    --config.file=/etc/prometheus/prometheus.yml \
    --storage.tsdb.path=/var/lib/prometheus \
    --storage.tsdb.retention.time=168h \
    --web.console.templates=/etc/prometheus/consoles \
    --web.console.libraries=/etc/prometheus/console_libraries \
    --web.listen-address=0.0.0.0:9090 \
    --web.enable-lifecycle
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now prometheus

echo "==> [VM1] Installing Alertmanager..."
AM_VER="0.26.0"
wget -q https://github.com/prometheus/alertmanager/releases/download/v${AM_VER}/alertmanager-${AM_VER}.linux-amd64.tar.gz
tar xzf alertmanager-${AM_VER}.linux-amd64.tar.gz
cp alertmanager-${AM_VER}.linux-amd64/alertmanager /usr/local/bin/
cp alertmanager-${AM_VER}.linux-amd64/amtool /usr/local/bin/
chown alertmanager:alertmanager /usr/local/bin/alertmanager /usr/local/bin/amtool

mkdir -p /etc/alertmanager /var/lib/alertmanager
cp ${REPO_DIR}/vm1/alertmanager.yml /etc/alertmanager/alertmanager.yml
sed -i "s/VM3/${VM3_IP}/g" /etc/alertmanager/alertmanager.yml
chown -R alertmanager:alertmanager /etc/alertmanager /var/lib/alertmanager

cat > /etc/systemd/system/alertmanager.service <<'EOF'
[Unit]
Description=Alertmanager
After=network.target

[Service]
User=alertmanager
Group=alertmanager
Type=simple
ExecStart=/usr/local/bin/alertmanager \
    --config.file=/etc/alertmanager/alertmanager.yml \
    --storage.path=/var/lib/alertmanager \
    --web.listen-address=0.0.0.0:9093
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now alertmanager

echo "==> [VM1] Installing node-exporter..."
NODE_VER="1.8.2"
wget -q https://github.com/prometheus/node_exporter/releases/download/v${NODE_VER}/node_exporter-${NODE_VER}.linux-amd64.tar.gz
tar xzf node_exporter-${NODE_VER}.linux-amd64.tar.gz
cp node_exporter-${NODE_VER}.linux-amd64/node_exporter /usr/local/bin/
chown node_exporter:node_exporter /usr/local/bin/node_exporter

cat > /etc/systemd/system/node_exporter.service <<'EOF'
[Unit]
Description=Node Exporter
After=network.target

[Service]
User=node_exporter
Group=node_exporter
Type=simple
ExecStart=/usr/local/bin/node_exporter
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now node_exporter

echo "==> [VM1] Installing blackbox-exporter..."
BB_VER="0.25.0"
wget -q https://github.com/prometheus/blackbox_exporter/releases/download/v${BB_VER}/blackbox_exporter-${BB_VER}.linux-amd64.tar.gz
tar xzf blackbox_exporter-${BB_VER}.linux-amd64.tar.gz
cp blackbox_exporter-${BB_VER}.linux-amd64/blackbox_exporter /usr/local/bin/
chown blackbox_exporter:blackbox_exporter /usr/local/bin/blackbox_exporter

mkdir -p /etc/blackbox_exporter
cp ${REPO_DIR}/vm1/blackbox.yml /etc/blackbox_exporter/blackbox.yml
sed -i "s/VM3/${VM3_IP}/g" /etc/blackbox_exporter/blackbox.yml
chown blackbox_exporter:blackbox_exporter /etc/blackbox_exporter/blackbox.yml

cat > /etc/systemd/system/blackbox_exporter.service <<'EOF'
[Unit]
Description=Blackbox Exporter
After=network.target

[Service]
User=blackbox_exporter
Group=blackbox_exporter
Type=simple
ExecStart=/usr/local/bin/blackbox_exporter --config.file=/etc/blackbox_exporter/blackbox.yml
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now blackbox_exporter

echo "==> [VM1] Opening firewall ports (ufw)..."
for p in 9090 9093 9100 9115; do ufw allow ${p}/tcp || true; done

echo "==> [VM1] Done."
echo "   Prometheus:  http://${VM1_IP}:9090"
echo "   Alertmanager: http://${VM1_IP}:9093"
echo "   Blackbox:     http://${VM1_IP}:9115"
echo "   Node exporter: http://${VM1_IP}:9100"
