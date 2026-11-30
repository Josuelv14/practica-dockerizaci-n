import asyncio
import json
import os
import sys
import urllib.error
import urllib.request

import websockets


base = os.environ.get("PROXY_URL", "http://localhost:8000")
ws_base = base.replace("http://", "ws://").replace("https://", "wss://")


def request(method, path, body=None, headers=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(base + path, data=data, headers=headers or {}, method=method)
    try:
        response = urllib.request.urlopen(req, timeout=10)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        return response.status, response.headers.get("X-Upstream-Addr", "(sin encabezado)"), json.loads(response.read())


def main():
    status, upstream, order = request(
        "POST",
        "/orders/",
        {"product": "Prueba WS replicas", "quantity": 1, "unit_price": "2.00"},
        {"Content-Type": "application/json", "X-Idempotency-Key": "ws-replicas-evidencia"},
    )
    order_id = order["id"]
    print(f"POST creado id={order_id} status={status} upstream={upstream}")

    async def watch():
        uri = f"{ws_base}/ws/orders/{order_id}"
        async with websockets.connect(uri, open_timeout=10) as websocket:
            initial = json.loads(await asyncio.wait_for(websocket.recv(), timeout=10))
            print(f"WS conectado pedido={order_id} mensaje={initial}")
            received = None
            for attempt in range(1, 31):
                try:
                    ready_status, ready_upstream, ready_order = request("POST", f"/orders/{order_id}/ready")
                    print(
                        f"POST ready intento={attempt} pedido_status={ready_order.get('status')} "
                        f"http={ready_status} upstream={ready_upstream}"
                    )
                    if ready_status == 200:
                        try:
                            message = await asyncio.wait_for(websocket.recv(), timeout=1)
                            received = json.loads(message)
                            print(f"WS aviso recibido intento={attempt} mensaje={received}")
                        except asyncio.TimeoutError:
                            print(f"WS aviso NO recibido intento={attempt}")
                        break
                except Exception as exc:
                    print(f"POST ready intento={attempt} error={exc}")
            if received is None:
                print("REGISTRO: el WebSocket no recibio order_ready")

    asyncio.run(watch())


if __name__ == "__main__":
    main()
