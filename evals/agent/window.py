"""Bound local Claude Code campaigns to one subscription window."""
import json
import subprocess
import sys
import time
from threading import Event


def decode(stdout):
    result = None
    window = {}
    for line in stdout.splitlines():
        event = json.loads(line)
        if event.get("type") == "rate_limit_event":
            info = event.get("rate_limit_info", {})
            five = info.get("unifiedWindows", {}).get("five_hour", {})
            if five:
                window = {key: five.get(key) for key in ("status", "utilization", "resetsAt")}
                window["overage"] = info.get("isUsingOverage")
        if event.get("type") == "result":
            result = event
    if not result:
        raise ValueError("No CLI result")
    return result, window


def guard(window, deadline):
    if not deadline:
        return
    if not window or window.get("resetsAt") != deadline:
        raise SystemExit("Claude window unavailable or changed")
    if window["overage"] is not False or window["status"] not in ("allowed", "allowed_warning"):
        raise SystemExit("Subscription limit or overage")
    if window["utilization"] is None or window["utilization"] >= 1:
        raise SystemExit("Subscription allowance exhausted")


def ready(deadline):
    while True:
        if deadline and time.time() + 125 >= deadline:
            raise SystemExit("Insufficient time for another trial before reset")
        if sys.platform != "darwin":
            return
        pressure = subprocess.check_output(["/usr/sbin/sysctl", "-n", "kern.memorystatus_vm_pressure_level"], text=True)
        if pressure.strip() == "1":
            return
        Event().wait(20)
