#!/usr/bin/env bash
#
# VM3 - Flask Webhook Receiver
# Run as root (or with sudo). Installs node-exporter, Python deps, deploys Flask app.
#
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

VM1_IP="${VM1_IP:-REPLACE_WITH_VM1_IP}"   # Prometheus / blackbox host
FLASK_PORT=5000

echo "==> [VM3] Updating system..."
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    python3 python3-pip python3-venv curl wget gnupg

echo "==> [VM3] Creating flaskuser..."
id -u flaskuser >/dev/null 2>&1 || useradd -r -s /usr/bin/nologin flaskuser

echo "==> [VM3] Installing Python dependencies..."
python3 -m pip install --upgrade pip
python3 -m pip install -r ${REPO_DIR}/vm3/requirements.txt 2>/dev/null \
    || python3 -m pip install flask prometheus-client werkzeug gunicorn

echo "==> [VM3] Deploying Flask app..."
mkdir -p /opt/flask_monitor /var/log/flask_monitor
cp ${REPO_DIR}/vm3/app.py /opt/flask_monitor/app.py
cp ${REPO_DIR}/vm3/requirements.txt /opt/flask_monitor/requirements.txt
chown -R flaskuser:flaskuser /opt/flask_monitor /var/log/flask_monitor

echo "==> [VM3] Installing systemd service..."
cp ${REPO_DIR}/vm3/flask.service /etc/systemd/system/flask.service
systemctl daemon-reload
systemctl enable --now flask
systemctl status flask --no-pager || true

echo "==> [VM3] Installing node-exporter..."
NODE_EXPORTER_VER="1.8.2"
wget -q https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXPORTER_VER}/node_exporter-${NODE_EXPORTER_VER}.linux-amd64.tar.gz
tar xzf node_exporter-${NODE_EXPORTER_VER}.linux-amd64.tar.gz
cp node_exporter-${NODE_EXPORTER_VER}.linux-amd64/node_exporter /usr/local/bin/
chown root:root /usr/local/bin/node_exporter

cat > /etc/systemd/system/node_exporter.service <<'EOF'
[Unit]
Description=Node Exporter
After=network.target

[Service]
User=node_exporter
Group=node_exporter
Type=simple
ExecStart=/usr/local/bin/node_exporter --path.rootfs=/host
Restart=always

[Install]
WantedBy=multi-user.target
EOF

id -u node_exporter >/dev/null 2>&1 || useradd -rs /bin/false node_exporter
systemctl daemon-reload
systemctl enable --now node_exporter

echo "==> [VM3] Opening firewall ports (ufw)..."
ufw allow 5000/tcp || true
ufw allow 9100/tcp || true

echo "==> [VM3] Done."
echo "   Verify: curl http://localhost:5000/health"
echo "   Verify: curl -u monitor:changeme http://localhost:5000/metrics"
echo "   Verify: curl -X POST http://localhost:5000/webhook -H 'Content-Type: application/json' -d '{\"status\":\"firing\",\"alerts\":[{\"labels\":{\"alertname\":\"test\",\"severity\":\"critical\"}}]}'"
