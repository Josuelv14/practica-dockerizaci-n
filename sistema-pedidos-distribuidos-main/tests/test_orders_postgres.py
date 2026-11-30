import os
import unittest

from src.models import OrderCreate, OrderStatus
from src.services.orders import OrdersService


@unittest.skipUnless(
    os.getenv("DB_HOST") and os.getenv("RUN_POSTGRES_TESTS") == "1",
    "requiere PostgreSQL configurado y RUN_POSTGRES_TESTS=1",
)
class OrdersPostgresTests(unittest.TestCase):
    def setUp(self):
        self.service = OrdersService()

    def test_idempotency_and_status_persist(self):
        data = OrderCreate(product="Postgres", quantity=2, unit_price="3.25")
        first = self.service.create_order(data, "postgres-test-key")
        second = self.service.create_order(data, "postgres-test-key")
        self.assertEqual(first.id, second.id)
        updated = self.service.update_status(first.id, OrderStatus.READY)
        self.assertEqual(updated.status, OrderStatus.READY)
        self.assertEqual(self.service.get_order(first.id).status, OrderStatus.READY)
