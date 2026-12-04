"""Run Rails tests and exercise the HTTP service, queue and database across restarts."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
import shlex
import subprocess
import time
from urllib import request
from uuid import uuid4

COMPOSE = [
    *shlex.split(os.environ.get("COMPOSE", "docker compose")),
    "-p",
    f"deletion-check-{uuid4().hex[:12]}",
]


def compose(*args, capture=False):
    result = subprocess.run(
        [*COMPOSE, *args],
        env={**os.environ, "LAB_PORT": "0"},
        check=True,
        text=True,
        stdout=subprocess.PIPE if capture else None,
        timeout=600,
    )
    return result.stdout.strip() if capture else None


def endpoint():
    return "http://" + compose("port", "web", "3000", capture=True)


def submit(base):
    intake = request.Request(
        base + "/requests",
        data=b'{"subject_ref":"sample-0001"}',
        headers={"Content-Type": "application/json", "Idempotency-Key": "req-restart"},
    )
    with request.urlopen(intake, timeout=5) as response:
        return response.status, json.load(response)["status_url"]


def read_json(url):
    with request.urlopen(url, timeout=5) as response:
        return json.load(response)


def sql(statement):
    return compose(
        "exec",
        "-T",
        "db",
        "psql",
        "-U",
        "postgres",
        "-d",
        "deletion_desk_development",
        "-At",
        "-v",
        "ON_ERROR_STOP=1",
        "-c",
        statement,
        capture=True,
    )


def check_restart():
    compose("up", "-d", "--wait", "--no-deps", "web")
    base = endpoint()
    with ThreadPoolExecutor(max_workers=4) as clients:
        replies = list(clients.map(submit, [base] * 4))
    assert sorted(code for code, _ in replies) == [200, 200, 200, 201], replies
    paths = {path for _, path in replies}
    assert len(paths) == 1, replies
    path = paths.pop()
    queued = read_json(base + path + ".json")
    assert [event["state"] for event in queued["history"]] == ["queued"], queued
    assert sql("SELECT count(*) FROM solid_queue_ready_executions") == "1"

    # The worker has never started. Recreate the API and restart PostgreSQL with its volume.
    compose("stop", "web")
    compose("restart", "db")
    compose("up", "-d", "--wait", "db")
    compose("up", "-d", "--wait", "--force-recreate", "--no-deps", "web")
    base = endpoint()
    assert read_json(base + path + ".json") == queued
    compose("up", "-d", "--no-deps", "worker")
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        completed = read_json(base + path + ".json")
        if completed["status"] == "completed":
            break
        time.sleep(0.2)
    else:
        raise AssertionError(f"worker did not finish: {completed}")
    assert completed["history"][0] == queued["history"][0]
    assert [(e["state"], e["deleted_count"]) for e in completed["history"]] == [
        ("queued", None),
        ("completed", 2),
    ]
    assert sql("SELECT subject_ref FROM sample_records ORDER BY id") == "sample-0002"
    compose("up", "-d", "--wait", "--force-recreate", "--no-deps", "web", "worker")
    base = endpoint()
    assert read_json(base + path + ".json") == completed
    with request.urlopen(base + path, timeout=5) as response:
        assert "2 sample records deleted" in response.read().decode()
    assert submit(base) == (200, path)
    assert read_json(base + path + ".json") == completed
    # Redeliver through the real queue after a new row appears for the same subject.
    sql(
        "INSERT INTO sample_records (subject_ref, label) VALUES ('sample-0001', 'later')"
    )
    compose(
        "exec",
        "-T",
        "web",
        "bin/rails",
        "runner",
        f"FulfillDeletionJob.perform_later({int(completed['id'])})",
    )
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if (
            sql("SELECT count(*) FROM solid_queue_jobs WHERE finished_at IS NOT NULL")
            == "2"
        ):
            break
        time.sleep(0.2)
    else:
        raise AssertionError("worker did not acknowledge both deliveries")
    assert (
        sql("SELECT label FROM sample_records WHERE subject_ref = 'sample-0001'")
        == "later"
    )
    assert read_json(base + path + ".json") == completed
    print(
        "Restart scenario passed: four submissions, two job deliveries, one completion, preserved history."
    )


def main():
    try:
        compose("build", "web", "worker")
        compose("up", "-d", "--wait", "db")
        compose(
            "run",
            "--rm",
            "--no-deps",
            "-e",
            "RAILS_ENV=test",
            "web",
            "bin/rails",
            "db:prepare",
        )
        compose(
            "run",
            "--rm",
            "--no-deps",
            "-e",
            "RAILS_ENV=test",
            "web",
            "bin/rails",
            "test",
        )
        compose("run", "--rm", "--no-deps", "web", "bin/rails", "db:prepare")
        check_restart()
    except Exception:
        compose("logs", "--tail", "60", "web", "worker")
        raise
    finally:
        compose("down", "-v", "--rmi", "local")


if __name__ == "__main__":
    main()
