#!/usr/bin/env bash
#
# VM2 - Grafana
# Run as root (or sudo). Replace placeholder IPs before running.
#
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

VM1_IP="${VM1_IP:-REPLACE_WITH_VM1_IP}"

echo "==> [VM2] Installing Grafana..."
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y software-properties-common curl gnupg
mkdir -p /etc/apt/keyrings/
curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor -o /etc/apt/keyrings/grafana.gpg
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" \
    > /etc/apt/sources.list.d/grafana.list
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y grafana

echo "==> [VM2] Starting Grafana..."
systemctl daemon-reload
systemctl enable --now grafana-server

echo "==> [VM2] Opening firewall port 3000..."
ufw allow 3000/tcp || true

echo "==> [VM2] Deploying Grafana provisioning (datasource + dashboards)..."
mkdir -p /etc/grafana/provisioning/datasources /etc/grafana/provisioning/dashboards
cp ${REPO_DIR}/vm2/provisioning/datasources/prometheus.yml /etc/grafana/provisioning/datasources/prometheus.yml
cp ${REPO_DIR}/vm2/provisioning/dashboards/dashboard.yml /etc/grafana/provisioning/dashboards/dashboard.yml
sed -i "s/VM1/${VM1_IP}/g" /etc/grafana/provisioning/datasources/prometheus.yml

mkdir -p /var/lib/grafana/dashboards
cp ${REPO_DIR}/vm2/dashboards/*.json /var/lib/grafana/dashboards/
chown -R grafana:grafana /etc/grafana /var/lib/grafana

echo "==> [VM2] Restarting Grafana to apply provisioning..."
systemctl restart grafana-server

echo "==> [VM2] Done."
echo "   Grafana: http://REPLACE_WITH_VM2_IP:3000"
echo "   Default login: admin / admin"
echo "   Prometheus datasource auto-added: http://${VM1_IP}:9090"
echo "   Dashboards auto-imported from /var/lib/grafana/dashboards"
