import os
import unittest
from unittest.mock import patch

from src.services.billing_client import BillingClient
from src.services.kitchen_client import KitchenClient


class ContainerConfigTests(unittest.TestCase):
    def test_clients_read_hosts_and_ports_from_environment(self):
        with patch.dict(os.environ, {
            "BILLING_HOST": "billing",
            "BILLING_PORT": "51001",
            "KITCHEN_HOST": "kitchen",
            "KITCHEN_PORT": "51002",
        }):
            self.assertEqual(BillingClient().address, "billing:51001")
            self.assertEqual(KitchenClient().address, ("kitchen", 51002))

    def test_clients_keep_localhost_defaults(self):
        keys = ("BILLING_HOST", "BILLING_PORT", "KITCHEN_HOST", "KITCHEN_PORT")
        with patch.dict(os.environ, {}, clear=False):
            for key in keys:
                os.environ.pop(key, None)
            self.assertEqual(BillingClient().address, "127.0.0.1:50051")
            self.assertEqual(KitchenClient().address, ("127.0.0.1", 50052))


if __name__ == "__main__":
    unittest.main()
