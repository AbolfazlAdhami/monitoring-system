"""
Flask Webhook Receiver for Alertmanager
=======================================
Endpoints:
  POST  /webhook   - Alertmanager sends alerts here (saved to local file)
  GET  /health     - Health check (used by blackbox-exporter HTTP prober)
  GET  /metrics    - Prometheus metrics (HTTP Basic Auth protected)

Counters exposed:
  alerts_total{severity}          - total alerts received per severity
  alerts_critical_total           - total critical alerts
  alerts_warning_total            - total warning alerts
"""

import json
import os
import threading
from datetime import datetime, timezone

from flask import Flask, request, jsonify, Response
from werkzeug.security import check_password_hash, generate_password_hash
from prometheus_client import Counter, generate_latest, CONTENT_TYPE_LATEST

app = Flask(__name__)

# ---------------------------------------------------------------------------
# Configuration (override via environment variables)
# ---------------------------------------------------------------------------
ALERTS_FILE = os.environ.get("ALERTS_FILE", "/var/log/flask_monitor/alerts.log")
METRICS_USER = os.environ.get("METRICS_USER", "monitor")
# Store a SHA-256 hash; set METRICS_PASS_HASH or METRICS_PASS
METRICS_PASS_HASH = os.environ.get(
    "METRICS_PASS_HASH",
    generate_password_hash(os.environ.get("METRICS_PASS", "changeme")),
)

# ---------------------------------------------------------------------------
# Prometheus metrics
# ---------------------------------------------------------------------------
alerts_total = Counter(
    "alerts_total",
    "Total alerts received by the webhook",
    ["severity"],
)
alerts_critical_total = Counter(
    "alerts_critical_total",
    "Total critical alerts received",
)
alerts_warning_total = Counter(
    "alerts_warning_total",
    "Total warning alerts received",
)

# Export zero-valued time series before the first Alertmanager delivery so the
# Flask dashboard can show its counters immediately after deployment.
for _severity in ("critical", "warning", "unknown"):
    alerts_total.labels(severity=_severity).inc(0)
alerts_critical_total.inc(0)
alerts_warning_total.inc(0)

alerts_lock = threading.Lock()


def _ensure_alerts_dir():
    os.makedirs(os.path.dirname(ALERTS_FILE), exist_ok=True)


def save_alert(alert_record):
    """Append a single alert record as one JSON line to ALERTS_FILE."""
    _ensure_alerts_dir()
    with alerts_lock:
        with open(ALERTS_FILE, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(alert_record, ensure_ascii=False) + "\n")


def _basic_auth_required(view_fn):
    from functools import wraps

    @wraps(view_fn)
    def decorated(*args, **kwargs):
        auth = request.authorization
        if not auth or not check_password_hash(METRICS_PASS_HASH, auth.password or ""):
            return Response(
                "Could not verify your access level for that URL.\n"
                'You have to login with proper credentials',
                401,
                {"WWW-Authenticate": 'Basic realm="Flask Metrics"'},
            )
        return view_fn(*args, **kwargs)

    return decorated


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------
@app.route("/", methods=["GET"])
def index():
    return (
        "Flask Webhook Receiver is running.\n"
        "Endpoints: POST /webhook, GET /health, GET /metrics (basic auth)\n",
        200,
        {"Content-Type": "text/plain"},
    )


@app.route("/webhook", methods=["POST"])
def webhook():
    """
    Receive alerts from Alertmanager.

    Expected payload (Alertmanager webhook format):
    {
      "version": "1",
      "status": "firing|resolved",
      "receiver": "...",
      "groupLabels": {...},
      "commonLabels": {...},
      "commonAnnotations": {...},
      "externalURL": "...",
      "alerts": [
        {
          "status": "firing|resolved",
          "labels": { "alertname": ..., "severity": ..., "instance": ..., ... },
          "annotations": {...},
          "startsAt": "...",
          "endsAt": "...",
          "generatorURL": "..."
        }
      ]
    }
    """
    data = request.get_json(force=True, silent=True)
    if data is None:
        return jsonify({"error": "invalid JSON"}), 400

    am_status = data.get("status", "")
    alerts = data.get("alerts", []) or []
    received_at = datetime.now(timezone.utc).isoformat()

    for alert in alerts:
        # Enrich the alert with metadata before persisting
        record = dict(alert)
        record["received_at"] = received_at
        record["alertmanager_status"] = am_status
        record["receiver"] = data.get("receiver", "")

        labels = alert.get("labels", {}) or {}
        severity = labels.get("severity", "unknown")

        save_alert(record)

        # Update Prometheus counters
        alerts_total.labels(severity=severity).inc()
        if severity == "critical":
            alerts_critical_total.inc()
        elif severity == "warning":
            alerts_warning_total.inc()

    return (
        jsonify({"status": "received", "count": len(alerts)}),
        200,
    )


@app.route("/health", methods=["GET"])
def health():
    """
    Simple health endpoint. No external dependencies in this app,
    so it always returns OK (unless the process itself is unhealthy).
    blackbox-exporter probes this via HTTP GET.
    """
    return (
        jsonify(
            {
                "status": "up",
                "service": "flask-webhook-receiver",
                "checked_at": datetime.now(timezone.utc).isoformat(),
            }
        ),
        200,
    )


@app.route("/metrics", methods=["GET"])
@_basic_auth_required
def metrics():
    """Expose Prometheus metrics. Protected by HTTP Basic Auth."""
    return Response(
        generate_latest(),
        status=200,
        mimetype=CONTENT_TYPE_LATEST,
    )


if __name__ == "__main__":
    # Dev only. Production should use gunicorn/systemd (see flask.service).
    app.run(host="0.0.0.0", port=5000, debug=False)
