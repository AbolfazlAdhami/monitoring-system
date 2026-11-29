# 🛰️ Full-Stack Monitoring and Alerting System

Distributed monitoring stack: **Prometheus + node-exporter + blackbox-exporter +
Grafana + Alertmanager + a custom Flask webhook receiver**.

## VM topology

| VM | Role | Exporters / Services |
|----|------|----------------------|
| VM1 | Prometheus + Alertmanager | node-exporter, blackbox-exporter |
| VM2 | Grafana | node-exporter |
| VM3 | Flask Webhook Receiver | node-exporter, Flask app |

---

## 🐳 Option 1: Local test with Docker Compose (recommended for macOS)

If you don't have 3 VMs handy, run the whole stack locally with Docker:

```bash
cd /Users/abolfazl/monitoring-system
docker compose up -d --build
```

### Services & credentials

| Service | URL | Credentials |
|---------|-----|-------------|
| Prometheus | `http://localhost:9090` | — |
| Alertmanager | `http://localhost:9093` | — |
| Grafana | `http://localhost:3001` | `abolfazl` / `abollfazl123` |
| Flask `/health` | `http://localhost:5000/health` | — |
| Flask `/metrics` | `http://localhost:5000/metrics` | `abolfazl` / `abollfazl123` |
| Flask `/webhook` | `http://localhost:5000/webhook` | POST JSON |
| Blackbox exporter | `http://localhost:9115` | — |

### Quick verification

```bash
# All containers running
docker compose ps

# Prometheus healthy
curl -s http://localhost:9090/-/healthy

# Flask health
curl -s http://localhost:5000/health

# Flask metrics (basic auth)
curl -s -u abolfazl:abollfazl123 http://localhost:5000/metrics | grep alerts_

# Send a test alert to the webhook
curl -s -X POST http://localhost:5000/webhook \
  -H 'Content-Type: application/json' \
  -d '{"status":"firing","alerts":[{"labels":{"alertname":"TestAlert","severity":"critical","instance":"test"}}]}'

# View saved alerts
docker compose logs flask
```

Stop the stack:
```bash
docker compose down
```

---

## 🖥️ Option 2: Deploy on 3 Ubuntu VMs (production)

Copy the full repository to each VM (or mount it at the same path), then run the matching script from the repository root. Set the `VM1_IP`, `VM2_IP`, and `VM3_IP` environment variables for the VM addresses before running the scripts.

### VM1 — Prometheus + Alertmanager
```bash
sudo ./vm1/setup_vm1.sh
```
Services:
- Prometheus: `:9090` (retention 1 week via `--storage.tsdb.retention.time=168h`)
- Alertmanager: `:9093`
- node-exporter: `:9100`
- blackbox-exporter: `:9115`

### VM2 — Grafana
```bash
sudo ./vm2/setup_vm2.sh
```
- Grafana: `:3000` (admin / admin)
- Provisioning files auto-deployed:
  - `vm2/provisioning/datasources/prometheus.yml` → Prometheus data source
  - `vm2/provisioning/dashboards/dashboard.yml` → dashboard provider
  - Dashboards copied from `vm2/dashboards/` (node-exporter uses prebuilt dashboard ID 1860)

### VM3 — Flask Webhook Receiver
```bash
sudo ./vm3/setup_vm3.sh
```
- Flask app: `:5000` (run via gunicorn/systemd)
- node-exporter: `:9100`

Verify:
```bash
curl http://<VM3_IP>:5000/health
curl -u monitor:changeme http://<VM3_IP>:5000/metrics
```

---

## 🔑 Credentials used in this project

- **Flask `/metrics` Basic Auth**: `abolfazl` / `abollfazl123` (set via `METRICS_USER` / `METRICS_PASS`)
- **Grafana Docker admin**: `abolfazl` / `abollfazl123`; the VM package uses its default `admin` / `admin` on first login.

---

## 🗂️ File structure

```
.
├── docker-compose.yml              # Local Docker Compose stack
├── Dockerfile.flask                # Flask app container image
├── docker-configs/                 # Docker configs for Prometheus, Alertmanager, Blackbox, Grafana
│   ├── prometheus.yml
│   ├── alertmanager.yml
│   ├── blackbox.yml
│   ├── alert_rules.yml
│   └── grafana/
│       ├── provisioning/datasources/prometheus.yml
│       ├── provisioning/dashboards/dashboard.yml
│       └── dashboards/
│           ├── flask-app.json
│           └── blackbox-exporter.json
├── vm1/                            # VM1: Prometheus + Alertmanager
│   ├── setup_vm1.sh
│   ├── prometheus.yml
│   ├── alertmanager.yml
│   ├── blackbox.yml
│   └── alert_rules.yml
├── vm2/                            # VM2: Grafana
│   ├── setup_vm2.sh
│   ├── dashboards/
│   └── provisioning/
├── vm3/                            # VM3: Flask Webhook Receiver
│   ├── setup_vm3.sh
│   ├── app.py
│   ├── flask.service
│   └── requirements.txt
├── testing/
│   └── test_stress_ng.md           # stress-ng → memory alert → webhook test guide
├── .gitignore
└── README.md
```

---

## 🔑 Key design decisions

1. **Flask webhook (`/webhook`)** — accepts Alertmanager JSON, enriches each alert
   with `received_at` and `alertmanager_status`, appends one JSON line per alert
   to `/var/log/flask_monitor/alerts.log`, and increments Prometheus counters:
   `alerts_total{severity}`, `alerts_critical_total`, `alerts_warning_total`.
2. **`/health`** — always returns `{"status":"up"}` so blackbox-exporter's HTTP
   prober can monitor Flask availability.
3. **`/metrics`** — exposed by `prometheus_client`, protected with HTTP Basic
   Auth (configurable via `METRICS_USER` / `METRICS_PASS` env vars).
4. **Alert routing** — `critical` → Flask webhook; `warning` → email (SMTP).
5. **Prometheus scrape jobs** — node-exporters, Flask `/metrics` (with basic auth),
   blackbox ICMP for all targets, blackbox HTTP for Flask `/health`.
6. **Grafana provisioning** — datasource and dashboards auto-imported via
   `/etc/grafana/provisioning/` on container startup.

---

## 🧪 Testing (stress-ng)

See `testing/test_stress_ng.md`. Summary:

```bash
# On the target VM
sudo stress-ng --vm 2 --vm-bytes 80% --timeout 600s
```

Then confirm `CriticalMemoryUsage` fires in Prometheus, reaches Alertmanager,
and lands in Flask's `alerts.log` with `severity="critical"`.

---

## 🎁 Bonus ideas (implemented where practical)

- HTTP Basic Auth on Flask `/metrics` — ✅ (see `app.py` + `Dockerfile.flask` env)
- Basic Auth for Prometheus scrape of Flask — ✅ (`basic_auth` in `prometheus.yml`)
- Grafana alerts / geo map — configure in Grafana UI (data source = Prometheus)
