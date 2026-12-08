"""Run ONE real Add Pose job (the app's pipeline) and save the outline the server returns.

Usage:
  python3 marketing/tiktok/r01/outline_job.py new <post_dir> <image.jpg> "<pose name>" "<tag,tag>"
  python3 marketing/tiktok/r01/outline_job.py finish <post_dir> <job_id>   # resume a job already created
  python3 marketing/tiktok/r01/outline_job.py list                          # recent jobs of the account
Writes <post_dir>/raw/outline.png (byte-identical server output) and prints only status, jobId, poseId.
Credentials come from the E2E env file; they are read in-process and never printed or written.
"""
import json
import sys
import time
from pathlib import Path

import requests

BASE = "https://pose-extract-server-production.up.railway.app"
ENV_FILE = Path(__file__).resolve().parents[3] / "mobile/iosApp/maestro/e2e.local.env"


def load_env():
    env = {}
    for line in ENV_FILE.read_text().splitlines():
        if "=" in line and not line.lstrip().startswith("#"):
            key, value = line.split("=", 1)
            env[key.strip()] = value.strip().strip('"').strip("'")
    return env


def sign_in():
    env = load_env()
    signin = requests.post(
        f"{BASE}/api/auth/email/signin",
        json={"email": env["E2E_EMAIL_B"], "password": env["E2E_PASSWORD_B"]},
        timeout=60,
    )
    print("signin", signin.status_code)
    signin.raise_for_status()
    return {"Authorization": f"Bearer {signin.json()['accessToken']}"}


def create_job(auth, image, name, tags):
    with open(image, "rb") as fh:
        created = requests.post(
            f"{BASE}/api/extract-pose",
            headers=auth,
            files={"image": (Path(image).name, fh, "image/jpeg")},
            data={"name": name, "tags": tags, "description": "reference pose for a recreate-the-photo post"},
            timeout=120,
        )
    print("extract-pose", created.status_code)
    created.raise_for_status()
    job_id = created.json()["data"]["jobId"]
    print("jobId", job_id)
    return job_id


def finish_job(auth, post_dir, job_id):
    pose_id = None
    for _ in range(40):
        job = requests.get(f"{BASE}/api/extract-jobs/{job_id}", headers=auth, timeout=60).json()["data"]
        print("job", job["status"])
        if job["status"] == "succeeded":
            pose_id = job["poseId"]
            break
        if job["status"] in ("failed", "cancelled"):
            sys.exit(f"job ended: {job['status']}")
        time.sleep(12)
    if not pose_id:
        sys.exit("job did not finish in time")
    guide = requests.get(f"{BASE}/api/guides/{pose_id}", headers=auth, timeout=60)
    guide.raise_for_status()
    body = guide.json()
    skeleton = requests.get((body.get("data") or body)["skeletonUrl"], timeout=120)
    skeleton.raise_for_status()
    out = Path(post_dir) / "raw" / "outline.png"
    out.write_bytes(skeleton.content)
    print("poseId", pose_id, "outline bytes", len(skeleton.content))


def main(argv):
    auth = sign_in()
    if argv[0] == "new":
        finish_job(auth, argv[1], create_job(auth, argv[2], argv[3], argv[4]))
    elif argv[0] == "finish":
        finish_job(auth, argv[1], argv[2])
    elif argv[0] == "list":
        listed = requests.get(f"{BASE}/api/me/extract-jobs?limit=10", headers=auth, timeout=60).json()
        print(json.dumps(listed, indent=1)[:3000])


if __name__ == "__main__":
    main(sys.argv[1:])
