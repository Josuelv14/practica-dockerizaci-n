CREATE TABLE orders (
    id char(8) PRIMARY KEY,
    product varchar(200) NOT NULL,
    quantity integer NOT NULL,
    unit_price numeric(10,2) NOT NULL,
    total numeric(12,2) NOT NULL,
    status varchar(20) NOT NULL
);

CREATE TABLE idempotency_keys (
    key varchar(255) PRIMARY KEY,
    fingerprint varchar(64) NOT NULL,
    order_id char(8) NOT NULL REFERENCES orders(id)
);
