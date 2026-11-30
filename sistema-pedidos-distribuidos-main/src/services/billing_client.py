import os

import grpc

try:
    from src.proto import billing_pb2, billing_pb2_grpc
except ImportError:
    billing_pb2 = None
    billing_pb2_grpc = None


class BillingClient:
    def __init__(self, address=None, timeout=2):
        if address is None:
            host = os.getenv("BILLING_HOST", "127.0.0.1")
            port = os.getenv("BILLING_PORT", "50051")
            address = f"{host}:{port}"
        self.address = address
        self.timeout = timeout

    def process_payment(self, order_id: str, total: str):
        if billing_pb2 is None or billing_pb2_grpc is None:
            raise RuntimeError("Billing protobuf modules are not available")

        with grpc.insecure_channel(self.address) as channel:
            client = billing_pb2_grpc.BillingServiceStub(channel)
            return client.ProcessPayment(
                billing_pb2.PaymentRequest(order_id=order_id, total=total),
                timeout=self.timeout,
            )
