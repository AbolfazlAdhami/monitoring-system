# 🛰️ Full-Stack Monitoring and Alerting System

Distributed monitoring stack: **Prometheus + node-exporter + blackbox-exporter +
Grafana + Alertmanager + a custom Flask webhook receiver**.

## VM topology

| VM | Role | Exporters / Services |
|----|------|----------------------|
| VM1 | Prometheus + Alertmanager | node-exporter, blackbox-exporter |
| VM2 | Grafana | node-exporter |
| VM3 | Flask Webhook Receiver | node-exporter, Flask app |

Replace `REPLACE_WITH_VMx_IP` in every `setup_vmX.sh` and config file before deploying.

---

## Deployment order

### VM1 — Prometheus + Alertmanager
```bash
chmod +x setup_vm1.sh
sudo ./setup_vm1.sh
```
Services:
- Prometheus:  `:9090`  (retention 1 week via `--storage.tsdb.retention.time=168h`)
- Alertmanager: `:9093`
- node-exporter: `:9100`
- blackbox-exporter: `:9115`

### VM2 — Grafana
```bash
chmod +x setup_vm2.sh
sudo ./setup_vm2.sh
```
- Grafana: `:3000` (admin / admin)
- Provisioning files auto-deployed:
  - `vm2/provisioning/datasources/prometheus.yml` → Prometheus data source
  - `vm2/provisioning/dashboards/dashboard.yml` → dashboard provider
  - Dashboards copied from `vm2/dashboards/` (node-exporter uses prebuilt dashboard ID 1860)


### VM3 — Flask Webhook Receiver
```bash
chmod +x setup_vm3.sh
sudo ./setup_vm3.sh
```
- Flask app: `:5000` (run via gunicorn/systemd)
- node-exporter: `:9100`

Verify:
```bash
curl http://<VM3_IP>:5000/health
curl -u monitor:changeme http://<VM3_IP>:5000/metrics
```

---

## Key design decisions

1. **Flask webhook (`/webhook`)** — accepts Alertmanager JSON, enriches each alert
   with `received_at` and `alertmanager_status`, appends one JSON line per alert
   to `/var/log/flask_monitor/alerts.log`, and increments Prometheus counters:
   `alerts_total{severity}`, `alerts_critical_total`, `alerts_warning_total`.
2. **`/health`** — always returns `{"status":"up"}` so blackbox-exporter's HTTP
   prober can monitor Flask availability.
3. **`/metrics`** — exposed by `prometheus_client`, protected with HTTP Basic
   Auth (configurable via `METRICS_USER` / `METRICS_PASS` env vars).
4. **Alert routing** — `critical` → Flask webhook; `warning` → email (SMTP).
5. **Prometheus scrape jobs** — node-exporters on all VMs, Flask `/metrics`,
   blackbox ICMP for all VMs, blackbox HTTP for Flask `/health`.

---

## Testing (stress-ng)

See `testing/test_stress_ng.md`. Summary:

```bash
# On the target VM
sudo stress-ng --vm 2 --vm-bytes 80% --timeout 600s
```

Then confirm `CriticalMemoryUsage` fires in Prometheus, reaches Alertmanager,
and lands in Flask's `alerts.log` with `severity="critical"`.

---

## Bonus ideas (implemented where practical)

- HTTP Basic Auth on Flask `/metrics` — ✅ (see `app.py` + `flask.service` env)
- Basic Auth for Prometheus / blackbox-exporter — add `--web.basic-auth` / config
  `basic_auth` in scrape configs
- Grafana alerts / geo map — configure in Grafana UI (data source = Prometheus)
