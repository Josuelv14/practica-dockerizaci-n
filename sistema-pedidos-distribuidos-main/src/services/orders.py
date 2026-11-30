import hashlib
import json
import os
import secrets
import string
from decimal import Decimal

from src.models import Order, OrderCreate, OrderStatus

try:
    import psycopg
    from psycopg_pool import ConnectionPool
    from psycopg.rows import dict_row
except ImportError:
    psycopg = None
    ConnectionPool = None
    dict_row = None


class IdempotencyConflictError(Exception):
    """Raised when an idempotency key is reused for a different request."""


class OrdersService:
    def __init__(self) -> None:
        self._memory_orders: dict[str, Order] = {}
        self._memory_idempotency_keys: dict[str, tuple[str, str]] = {}
        self._pool = None

        db_host = os.getenv("DB_HOST")
        if db_host and psycopg is not None:
            conninfo = (
                f"host={db_host} "
                f"port={os.getenv('DB_PORT', '5432')} "
                f"dbname={os.getenv('DB_NAME', 'orders')} "
                f"user={os.getenv('DB_USER', 'orders')} "
                f"password={os.getenv('DB_PASSWORD', '')}"
            )
            self._pool = ConnectionPool(
                conninfo,
                min_size=1,
                max_size=10,
                open=True,
                kwargs={"row_factory": dict_row},
            )

    def _row_to_order(self, row: dict) -> Order:
        return Order(
            id=row["id"],
            product=row["product"],
            quantity=row["quantity"],
            unit_price=row["unit_price"],
            total=row["total"],
            status=OrderStatus(row["status"]),
        )

    def _new_id(self) -> str:
        alphabet = string.ascii_letters + string.digits
        return "".join(secrets.choice(alphabet) for _ in range(8))

    def create_order(self, order_data: OrderCreate, idempotency_key: str) -> Order:
        canonical_request = {
            "product": order_data.product,
            "quantity": order_data.quantity,
            "unit_price": format(order_data.unit_price, ".2f"),
        }
        payload = json.dumps(canonical_request, sort_keys=True, separators=(",", ":"))
        fingerprint = hashlib.sha256(payload.encode("utf-8")).hexdigest()

        if self._pool is None:
            previous = self._memory_idempotency_keys.get(idempotency_key)
            if previous is not None:
                previous_fingerprint, order_id = previous
                if previous_fingerprint != fingerprint:
                    raise IdempotencyConflictError
                return self._memory_orders[order_id]

            while True:
                order_id = self._new_id()
                if order_id not in self._memory_orders:
                    break
            order = Order(
                id=order_id,
                total=Decimal(order_data.quantity) * order_data.unit_price,
                **order_data.model_dump(),
            )
            self._memory_orders[order.id] = order
            self._memory_idempotency_keys[idempotency_key] = (fingerprint, order.id)
            return order

        while True:
            order_id = self._new_id()
            with self._pool.connection() as connection:
                with connection.transaction():
                    try:
                        with connection.transaction():
                            connection.execute(
                                """
                                INSERT INTO orders (id, product, quantity, unit_price, total, status)
                                VALUES (%s, %s, %s, %s, %s, %s)
                                """,
                                (
                                    order_id,
                                    order_data.product,
                                    order_data.quantity,
                                    order_data.unit_price,
                                    Decimal(order_data.quantity) * order_data.unit_price,
                                    OrderStatus.PENDING.value,
                                ),
                            )
                    except psycopg.errors.UniqueViolation:
                        continue

                    inserted = connection.execute(
                        """
                        INSERT INTO idempotency_keys (key, fingerprint, order_id)
                        VALUES (%s, %s, %s)
                        ON CONFLICT (key) DO NOTHING
                        RETURNING order_id
                        """,
                        (idempotency_key, fingerprint, order_id),
                    ).fetchone()

                    if inserted is not None:
                        row = connection.execute(
                            "SELECT id, product, quantity, unit_price, total, status FROM orders WHERE id = %s",
                            (order_id,),
                        ).fetchone()
                        return self._row_to_order(row)

                    connection.execute("DELETE FROM orders WHERE id = %s", (order_id,))
                    existing = connection.execute(
                        """
                        SELECT fingerprint, order_id
                        FROM idempotency_keys
                        WHERE key = %s
                        """,
                        (idempotency_key,),
                    ).fetchone()

                    if existing["fingerprint"] != fingerprint:
                        raise IdempotencyConflictError

                    row = connection.execute(
                        "SELECT id, product, quantity, unit_price, total, status FROM orders WHERE id = %s",
                        (existing["order_id"],),
                    ).fetchone()
                    return self._row_to_order(row)

    def list_orders(self) -> list[Order]:
        if self._pool is None:
            return list(self._memory_orders.values())
        with self._pool.connection() as connection:
            rows = connection.execute(
                "SELECT id, product, quantity, unit_price, total, status FROM orders"
            ).fetchall()
            return [self._row_to_order(row) for row in rows]

    def get_order(self, order_id: str) -> Order | None:
        if self._pool is None:
            return self._memory_orders.get(order_id)
        with self._pool.connection() as connection:
            row = connection.execute(
                "SELECT id, product, quantity, unit_price, total, status FROM orders WHERE id = %s",
                (order_id,),
            ).fetchone()
            return self._row_to_order(row) if row is not None else None

    def update_status(self, order_id: str, new_status: OrderStatus) -> Order | None:
        if self._pool is None:
            order = self._memory_orders.get(order_id)
            if order is None:
                return None
            updated_order = order.model_copy(update={"status": new_status})
            self._memory_orders[order_id] = updated_order
            return updated_order
        with self._pool.connection() as connection:
            with connection.transaction():
                row = connection.execute(
                    """
                    UPDATE orders
                    SET status = %s
                    WHERE id = %s
                    RETURNING id, product, quantity, unit_price, total, status
                    """,
                    (new_status.value, order_id),
                ).fetchone()
                return self._row_to_order(row) if row is not None else None
