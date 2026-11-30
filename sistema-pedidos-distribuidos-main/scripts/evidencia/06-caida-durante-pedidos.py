import json
import os
import subprocess
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone


ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BASE = os.environ.get("PROXY_URL")
OUTPUT = os.path.join(ROOT, "docs", "evidencias", "06-caida-durante-pedidos.txt")


def utcnow():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def compose(*args):
    return subprocess.run(
        ["docker", "compose", *args],
        cwd=ROOT,
        check=True,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    ).stdout.strip()


def request(method, path, body=None, headers=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        BASE + path,
        data=data,
        headers=headers or {},
        method=method,
    )
    try:
        response = urllib.request.urlopen(req, timeout=3)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        payload = response.read()
        try:
            decoded = json.loads(payload)
        except json.JSONDecodeError:
            decoded = {"raw": payload.decode(errors="replace")}
        return response.status, decoded


def one_api_container():
    ids = compose("ps", "-q", "api").splitlines()
    if not ids:
        raise RuntimeError("No hay contenedor api activo")
    return ids[0]


def main():
    os.makedirs(os.path.dirname(OUTPUT), exist_ok=True)
    os.environ["API_REPLICAS"] = "2"
    compose("up", "-d", "--build", "--scale", "api=2")
    global BASE
    if not BASE:
        published = compose("port", "proxy", "8080")
        port = published.strip().rsplit(":", 1)[-1]
        BASE = f"http://localhost:{port}"

    lines = []
    counter = 0
    running = True
    records = {}

    def log(message):
        line = f"{utcnow()} {message}"
        lines.append(line)
        print(line, flush=True)

    def create_loop():
        nonlocal counter
        while running:
            counter += 1
            key = f"caida-{counter}-{int(time.time())}"
            body = {"product": "Carga durante caida", "quantity": 1, "unit_price": "1.00"}
            try:
                status, payload = request(
                    "POST",
                    "/orders/",
                    body,
                    {"Content-Type": "application/json", "X-Idempotency-Key": key},
                )
                log(f"POST clave={key} http={status}")
                order_id = payload.get("id")
                if order_id:
                    records[order_id] = {"key": key, "body": body}
            except Exception as exc:
                log(f"POST clave={key} http=ERROR error={exc.__class__.__name__}")
            time.sleep(0.15)

    worker = threading.Thread(target=create_loop, daemon=True)
    worker.start()

    try:
        cases = [
            ("api-stop", "api", "stop"),
            ("kitchen-stop", "kitchen", "stop"),
            ("billing-stop", "billing", "stop"),
            ("db-stop", "db", "stop"),
        ]
        for name, service, action in cases:
            log(f"CASO {name}")
            if service == "api":
                container = one_api_container()
                subprocess.run(["docker", action, container], cwd=ROOT, check=True)
            else:
                subprocess.run(["docker", "compose", "stop", service], cwd=ROOT, check=True)
            time.sleep(4)
            codes = {}
            for order_id in list(records)[-10:]:
                try:
                    status, payload = request("GET", f"/orders/{order_id}")
                    codes[status] = codes.get(status, 0) + 1
                    log(
                        f"GET durante {name} id={order_id} "
                        f"http={status} status={payload.get('status', '-')}"
                    )
                except Exception as exc:
                    log(f"GET durante {name} id={order_id} error={exc.__class__.__name__}")
            log(f"CODIGOS durante {name}: {codes}")

            if service == "api":
                subprocess.run(["docker", "compose", "start", container], cwd=ROOT, check=True)
            else:
                subprocess.run(["docker", "compose", "start", service], cwd=ROOT, check=True)
            time.sleep(5)

            for order_id, record in list(records.items())[-20:]:
                try:
                    status, payload = request("GET", f"/orders/{order_id}")
                    order_status = payload.get("status")
                    if status == 200 and order_status == "PENDING":
                        pay_status, pay_payload = request("POST", f"/orders/{order_id}/pay")
                        log(
                            f"RECUPERACION PENDING id={order_id} "
                            f"/pay http={pay_status} status={pay_payload.get('status', '-')}"
                        )
                    elif status == 200 and order_status == "PAID":
                        dispatch_status, dispatch_payload = request(
                            "POST", f"/orders/{order_id}/dispatch"
                        )
                        log(
                            f"RECUPERACION PAID id={order_id} "
                            f"/dispatch http={dispatch_status} status={dispatch_payload.get('status', '-')}"
                        )

                    status, replay = request(
                        "POST",
                        "/orders/",
                        record["body"],
                        {"Content-Type": "application/json", "X-Idempotency-Key": record["key"]},
                    )
                    replay_id = replay.get("id")
                    if replay_id and replay_id != order_id:
                        log(f"REINTENTO DUPLICADO id_anterior={order_id} id_reintento={replay_id}")
                    elif replay_id:
                        log(f"REINTENTO idempotente id={order_id} http={status}")
                except Exception as exc:
                    log(f"RECUPERACION id={order_id} error={exc.__class__.__name__}")

        log("=== prueba docker kill frente a docker stop ===")
        container = one_api_container()
        subprocess.run(["docker", "stop", container], cwd=ROOT, check=True)
        time.sleep(3)
        log("docker stop: contenedor detenida manualmente")
        compose("start", container)
        time.sleep(3)

        container = one_api_container()
        subprocess.run(["docker", "kill", container], cwd=ROOT, check=True)
        time.sleep(6)
        ps = compose("ps")
        log("docker kill: restart: unless-stopped debe recrear o reiniciar")
        log(f"docker compose ps tras kill:\n{ps}")
    finally:
        running = False
        worker.join(timeout=2)
        with open(OUTPUT, "w", encoding="utf-8") as output:
            output.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
