\set ON_ERROR_STOP on
\timing on

BEGIN;

\copy customers (customer_id, first_name, last_name, email, country, created_at) FROM 'data/customers.csv' WITH (FORMAT csv, HEADER true)

\copy categories (category_id, category_name) FROM 'data/categories.csv' WITH (FORMAT csv, HEADER true)

\copy products (product_id, category_id, sku, product_name, unit_price, created_at) FROM 'data/products.csv' WITH (FORMAT csv, HEADER true)

\copy inventory (inventory_id, product_id, quantity, updated_at) FROM 'data/inventory.csv' WITH (FORMAT csv, HEADER true)

\copy orders (order_id, customer_id, order_date, status, total_amount) FROM 'data/orders.csv' WITH (FORMAT csv, HEADER true)

\copy order_items (order_item_id, order_id, product_id, quantity, unit_price) FROM 'data/order_items.csv' WITH (FORMAT csv, HEADER true)

\copy payments (payment_id, order_id, payment_method, payment_status, amount, payment_date) FROM 'data/payments.csv' WITH (FORMAT csv, HEADER true)

\copy inventory_movements (movement_id, inventory_id, movement_type, quantity_change, movement_date) FROM 'data/inventory_movements.csv' WITH (FORMAT csv, HEADER true)

DO $$
BEGIN
    IF (SELECT COUNT(*) FROM customers) <> 10000
    OR (SELECT COUNT(*) FROM categories) <> 50
    OR (SELECT COUNT(*) FROM products) <> 5000
    OR (SELECT COUNT(*) FROM inventory) <> 5000
    OR (SELECT COUNT(*) FROM orders) <> 50000
    OR (SELECT COUNT(*) FROM order_items) <> 150000
    OR (SELECT COUNT(*) FROM payments) <> 50000
    OR (SELECT COUNT(*) FROM inventory_movements) <> 29950
    THEN
        RAISE EXCEPTION 'Dataset row count validation failed';
    END IF;
END
$$;

COMMIT;

ANALYZE;
