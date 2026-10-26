import urllib.request, json
from pathlib import Path

env_path = Path(__file__).resolve().parent / ".env"
env_vars = dict(l.strip().split("=", 1) for l in env_path.read_text().splitlines() if "=" in l and not l.strip().startswith("#"))
token = env_vars["ADMIN_TOKEN"]

url = "https://dinesh03.pythonanywhere.com/api/admin/users/"
try:
    req = urllib.request.Request(url, headers={"Authorization": "Token " + token, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as r:
        data = json.loads(r.read().decode())
        print("Total users:", data.get("total", "N/A"))
        print()
        for u in data.get("users", []):
            uid = u["id"]
            uname = u["username"]
            email = u["email"]
            role = u["role"]
            is_staff = u.get("is_staff")
            is_su = u.get("is_superuser")
            print(f"  ID={uid}, username={repr(uname)}, email={repr(email)}, role={repr(role)}, is_staff={is_staff}, is_superuser={is_su}")
except Exception as e:
    print("Error:", e)
    import traceback; traceback.print_exc()
