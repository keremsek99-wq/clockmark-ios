"""Put a prepared timecard into the simulator app for a release check."""
import datetime
import json
from pathlib import Path
import subprocess
import sys
import uuid

BUNDLE = "com.keremsekerci.clockmark"
EPOCH = datetime.datetime(2001, 1, 1, tzinfo=datetime.timezone.utc)


def stamp(date):
    return (date.astimezone(datetime.timezone.utc) - EPOCH).total_seconds()


def card(kind, now):
    result = {
        "rules": {"worker": "", "rate": 2800, "sunday": False, "basis": "Weekly",
                  "perWeek": 40, "perDay": 8, "doubleTime": False},
        "shifts": [], "jobs": [],
    }
    if kind == "timer":
        # Seven minutes before the four-hour mark.
        started = now - datetime.timedelta(hours=3, minutes=53)
        result["timer"] = {"id": str(uuid.uuid4()).upper(), "started": stamp(started),
                           "job": "", "rate": 2800, "rest": 0}
    elif kind == "shift":
        midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
        result["shifts"] = [{"id": str(uuid.uuid4()).upper(), "day": stamp(midnight),
                             "start": 480, "end": 960, "pause": 0, "rate": 2800, "job": ""}]
    elif kind == "store":
        # A finished 45-hour week, then a shift running since this morning.
        midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
        monday = midnight - datetime.timedelta(days=midnight.weekday() + 7)
        result["rules"]["worker"] = "Alex Morgan"
        result["jobs"] = [{"id": str(uuid.uuid4()).upper(), "name": name, "rate": 2800}
                          for name in ("Warehouse A", "Inventory")]
        for n in range(5):
            late = n == 4
            result["shifts"].append({
                "id": str(uuid.uuid4()).upper(), "day": stamp(monday + datetime.timedelta(days=n)),
                "start": 960 if late else 450, "end": 90 if late else 1020, "pause": 30,
                "rate": 2800, "job": "Inventory" if late else "Warehouse A"})
        result["timer"] = {"id": str(uuid.uuid4()).upper(),
                           "started": stamp(now - datetime.timedelta(hours=6, minutes=12)),
                           "job": "Warehouse A", "rate": 2800, "rest": 0}
    return result


def main():
    device, app, kind = sys.argv[1:]
    subprocess.run(["xcrun", "simctl", "uninstall", device, BUNDLE], check=False)
    subprocess.run(["xcrun", "simctl", "install", device, app], check=True)
    if kind == "empty":
        return
    home = subprocess.check_output(["xcrun", "simctl", "get_app_container", device, BUNDLE, "data"], text=True).strip()
    folder = Path(home) / "Library/Application Support"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "clockmark-v1.json").write_text(json.dumps(card(kind, datetime.datetime.now().astimezone())))


if __name__ == "__main__":
    main()
