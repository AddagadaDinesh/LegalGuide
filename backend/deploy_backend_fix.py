"""
Phase 1: Deploy the fixed analytics/views.py to PythonAnywhere.
No user interaction required.
"""
import os, sys, json, time, urllib.request, urllib.error
from pathlib import Path

# Read .env manually to avoid dotenv dependency
env_path = Path(__file__).resolve().parent / ".env"
env_vars = {}
try:
    with open(env_path) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                env_vars[k.strip()] = v.strip()
except Exception as e:
    print(f"Warning: could not read .env: {e}")

PA_TOKEN = env_vars.get("PA_API_TOKEN", os.environ.get("PA_API_TOKEN", ""))
if not PA_TOKEN:
    print("ERROR: PA_API_TOKEN not found in .env")
    sys.exit(1)

BASE_URL = "https://dinesh03.pythonanywhere.com/api"
PA_BASE = "https://www.pythonanywhere.com/api/v0/user/Dinesh03"
DOMAIN = "dinesh03.pythonanywhere.com"
AUTH = {"Authorization": "Token " + PA_TOKEN}

# ── Upload fixed analytics/views.py ──────────────────────────────────────────
print("Uploading fixed analytics/views.py to PythonAnywhere...")
local_file = Path(__file__).resolve().parent / "analytics" / "views.py"
remote_path = "/home/Dinesh03/legalguide/analytics/views.py"

with open(local_file, "rb") as f:
    content = f.read()

boundary = "SyncBoundary2025fix"
parts = [
    f"--{boundary}\r\n".encode(),
    b'Content-Disposition: form-data; name="content"; filename="views.py"\r\n',
    b"Content-Type: application/octet-stream\r\n\r\n",
    content,
    f"\r\n--{boundary}--\r\n".encode(),
]
body = b"".join(parts)
hdrs = dict(AUTH)
hdrs["Content-Type"] = f"multipart/form-data; boundary={boundary}"

upload_url = f"{PA_BASE}/files/path{remote_path}"
req = urllib.request.Request(upload_url, data=body, headers=hdrs, method="POST")
try:
    with urllib.request.urlopen(req, timeout=60) as resp:
        print(f"  Upload success: HTTP {resp.status}")
except urllib.error.HTTPError as e:
    if e.code in (200, 201):
        print(f"  Upload success: HTTP {e.code}")
    else:
        body_err = e.read().decode()
        print(f"  FAILED to upload: HTTP {e.code} — {body_err}")
        sys.exit(1)

# ── Reload web app ────────────────────────────────────────────────────────────
print("Reloading PythonAnywhere web app...")
reload_url = f"{PA_BASE}/webapps/{DOMAIN}/reload/"
req2 = urllib.request.Request(reload_url, headers=AUTH, method="POST")
try:
    with urllib.request.urlopen(req2, timeout=60) as resp:
        print(f"  Reload success: HTTP {resp.status}")
except urllib.error.HTTPError as e:
    if e.code == 200:
        print(f"  Reload success: HTTP {e.code}")
    else:
        print(f"  FAILED to reload: HTTP {e.code} — {e.read().decode()}")
        sys.exit(1)

print("Waiting 8s for server to restart...")
time.sleep(8)

# ── Health check ──────────────────────────────────────────────────────────────
print("Health check:")
try:
    with urllib.request.urlopen(f"{BASE_URL}/health/", timeout=15) as r:
        print(f"  {r.read().decode()}")
except Exception as e:
    print(f"  Health check error: {e}")

print()
print("DONE. Backend fix deployed successfully.")
print("Now run delete_admin_user.py to delete the 'admin' account.")
