# Testing: Memory Alert → Flask Webhook

This test proves the full flow: stress-ng raises memory → Prometheus fires
`CriticalMemoryUsage` → Alertmanager routes it to the Flask webhook → Flask
saves the alert to `alerts.log` and increments Prometheus counters.

## Prerequisites

- VM1: Prometheus + Alertmanager running
- VM3: Flask app running on port 5000
- `stress-ng` installed on the VM you want to stress (typically VM1 or any node-exporter target)

## 1. Install stress-ng (on the target VM)

```bash
sudo apt-get update -y
sudo apt-get install -y stress-ng
```

## 2. Verify Flask webhook is reachable

```bash
# Health endpoint (blackbox probes this)
curl http://<VM3_IP>:5000/health

# Metrics endpoint (basic auth)
curl -u monitor:changeme http://<VM3_IP>:5000/metrics

# Test POST (simulate an alert)
curl -X POST http://<VM3_IP>:5000/webhook \
  -H 'Content-Type: application/json' \
  -d '{"status":"firing","alerts":[{"labels":{"alertname":"TestAlert","severity":"critical","instance":"vm3"}}]}'

# Check the saved file
sudo cat /var/log/flask_monitor/alerts.log
```

## 3. Confirm the alert rule is loaded in Prometheus

Go to `http://<VM1_IP>:9090/alerts` or query:

```
http://<VM1_IP>:9090/api/v1/rules
```

You should see `CriticalMemoryUsage` with severity `critical`.

## 4. Run stress-ng to exceed the 95% memory threshold

On the target VM (e.g., VM1):

```bash
# Stress ~75% of system memory for 10 minutes
sudo stress-ng --vm 2 --vm-bytes 80% --timeout 600s
```

Wait ~1–2 minutes (rule `for: 1m`).

## 5. Verify the alert fires

- **Prometheus UI**: `http://<VM1_IP>:9090/alerts` → `CriticalMemoryUsage` should show `firing`.
- **Alertmanager UI**: `http://<VM1_IP>:9093` → alert should be routed to `flask-webhook`.
- **Flask webhook log**:

```bash
sudo tail -f /var/log/flask_monitor/alerts.log
```

Expected JSON line (one per alert):

```json
{"status":"firing","labels":{"alertname":"CriticalMemoryUsage","severity":"critical","instance":"<VM_IP>"},"received_at":"...","alertmanager_status":"firing",...}
```

## 6. Verify Prometheus counters on Flask app

```bash
curl -s -u monitor:changeme http://<VM3_IP>:5000/metrics | grep alerts_
```

Expected output:

```
alerts_total{severity="critical"} 1
alerts_critical_total 1
alerts_warning_total 0
```

## 7. Verify email routing for warnings

Lower the stress or wait for a `warning`-severity rule (e.g., `HighMemoryUsage` > 80%).
Check the email inbox configured in `alertmanager.yml` (`admin@example.com`).

## Cleanup

```bash
sudo pkill stress-ng
```

The alert should go `resolved` once memory drops below threshold for the `for` duration.
