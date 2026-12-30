BEGIN;

CREATE TABLE customers (
    customer_id BIGINT PRIMARY KEY,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    country VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL
);

CREATE TABLE categories (
    category_id BIGINT PRIMARY KEY,
    category_name VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE products (
    product_id BIGINT PRIMARY KEY,
    category_id BIGINT NOT NULL
        REFERENCES categories(category_id),
    sku VARCHAR(50) NOT NULL UNIQUE,
    product_name VARCHAR(200) NOT NULL,
    unit_price NUMERIC(12,2) NOT NULL
        CHECK (unit_price > 0),
    created_at TIMESTAMPTZ NOT NULL
);

CREATE TABLE inventory (
    inventory_id BIGINT PRIMARY KEY,
    product_id BIGINT NOT NULL UNIQUE
        REFERENCES products(product_id),
    quantity INTEGER NOT NULL
        CHECK (quantity >= 0),
    updated_at TIMESTAMPTZ NOT NULL
);

CREATE TABLE orders (
    order_id BIGINT PRIMARY KEY,
    customer_id BIGINT NOT NULL
        REFERENCES customers(customer_id),
    order_date TIMESTAMPTZ NOT NULL,
    status VARCHAR(20) NOT NULL
        CHECK (
            status IN (
                'pending',
                'confirmed',
                'shipped',
                'delivered',
                'cancelled'
            )
        ),
    total_amount NUMERIC(12,2) NOT NULL
        CHECK (total_amount >= 0)
);

CREATE TABLE order_items (
    order_item_id BIGINT PRIMARY KEY,
    order_id BIGINT NOT NULL
        REFERENCES orders(order_id),
    product_id BIGINT NOT NULL
        REFERENCES products(product_id),
    quantity INTEGER NOT NULL
        CHECK (quantity > 0),
    unit_price NUMERIC(12,2) NOT NULL
        CHECK (unit_price > 0),
    line_total NUMERIC(12,2)
        GENERATED ALWAYS AS (
            quantity * unit_price
        ) STORED
);

CREATE TABLE payments (
    payment_id BIGINT PRIMARY KEY,
    order_id BIGINT NOT NULL UNIQUE
        REFERENCES orders(order_id),
    payment_method VARCHAR(30) NOT NULL
        CHECK (
            payment_method IN (
                'credit_card',
                'debit_card',
                'bank_transfer'
            )
        ),
    payment_status VARCHAR(20) NOT NULL
        CHECK (
            payment_status IN (
                'pending',
                'completed',
                'failed',
                'refunded'
            )
        ),
    amount NUMERIC(12,2) NOT NULL
        CHECK (amount >= 0),
    payment_date TIMESTAMPTZ NOT NULL
);

CREATE TABLE inventory_movements (
    movement_id BIGINT PRIMARY KEY,
    inventory_id BIGINT NOT NULL
        REFERENCES inventory(inventory_id),
    movement_type VARCHAR(20) NOT NULL
        CHECK (
            movement_type IN (
                'inbound',
                'outbound',
                'adjustment'
            )
        ),
    quantity_change INTEGER NOT NULL,
    movement_date TIMESTAMPTZ NOT NULL,
    CHECK (
        (movement_type = 'inbound'
            AND quantity_change > 0)
        OR
        (movement_type = 'outbound'
            AND quantity_change < 0)
        OR
        (movement_type = 'adjustment'
            AND quantity_change <> 0)
    )
);

CREATE INDEX idx_products_category_id
    ON products(category_id);

CREATE INDEX idx_orders_customer_id
    ON orders(customer_id);

CREATE INDEX idx_orders_order_date
    ON orders(order_date);

CREATE INDEX idx_order_items_order_id
    ON order_items(order_id);

CREATE INDEX idx_order_items_product_id
    ON order_items(product_id);

CREATE INDEX idx_inventory_movements_inventory_id
    ON inventory_movements(inventory_id);

CREATE INDEX idx_inventory_movements_date
    ON inventory_movements(movement_date);

COMMIT;
