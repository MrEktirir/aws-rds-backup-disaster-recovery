BEGIN;

-- Verify expected starting state.
DO $$
BEGIN
    IF (SELECT COUNT(*) FROM orders) <> 50000
       OR (SELECT MAX(order_id) FROM orders) <> 50000
       OR (SELECT COUNT(*) FROM order_items) <> 150000
       OR (SELECT COUNT(*) FROM payments) <> 50000
    THEN
        RAISE EXCEPTION 'Unexpected initial database state';
    END IF;
END $$;

-- Create 100 new orders.
INSERT INTO orders (
    order_id,
    customer_id,
    order_date,
    status,
    total_amount
)
SELECT
    50000 + n,
    n,
    transaction_timestamp(),
    'confirmed',
    0
FROM generate_series(1, 100) AS g(n);

-- Create three items per order.
INSERT INTO order_items (
    order_item_id,
    order_id,
    product_id,
    quantity,
    unit_price
)
SELECT
    150000 + ((n - 1) * 3) + i,
    50000 + n,
    p.product_id,
    i,
    p.unit_price
FROM generate_series(1, 100) AS g(n)
CROSS JOIN generate_series(1, 3) AS items(i)
JOIN products p
    ON p.product_id = ((n - 1) * 3) + i;

-- Calculate order totals.
UPDATE orders o
SET total_amount = totals.amount
FROM (
    SELECT
        order_id,
        SUM(line_total) AS amount
    FROM order_items
    WHERE order_id BETWEEN 50001 AND 50100
    GROUP BY order_id
) totals
WHERE o.order_id = totals.order_id;

-- Create matching payments.
INSERT INTO payments (
    payment_id,
    order_id,
    payment_method,
    payment_status,
    amount,
    payment_date
)
SELECT
    order_id,
    order_id,
    'credit_card',
    'completed',
    total_amount,
    transaction_timestamp()
FROM orders
WHERE order_id BETWEEN 50001 AND 50100;

-- Validate the transaction before committing.
DO $$
BEGIN
    IF (SELECT COUNT(*) FROM orders) <> 50100
       OR (SELECT COUNT(*) FROM order_items) <> 150300
       OR (SELECT COUNT(*) FROM payments) <> 50100
    THEN
        RAISE EXCEPTION 'Unexpected final row counts';
    END IF;

    IF EXISTS (
        SELECT o.order_id
        FROM orders o
        LEFT JOIN order_items oi
            ON oi.order_id = o.order_id
        WHERE o.order_id BETWEEN 50001 AND 50100
        GROUP BY o.order_id, o.total_amount
        HAVING COUNT(oi.order_item_id) <> 3
            OR SUM(oi.line_total)
                IS DISTINCT FROM o.total_amount
    ) THEN
        RAISE EXCEPTION 'New order integrity violation';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM orders o
        LEFT JOIN payments p
            ON p.order_id = o.order_id
        WHERE o.order_id BETWEEN 50001 AND 50100
          AND p.amount IS DISTINCT FROM o.total_amount
    ) THEN
        RAISE EXCEPTION 'New payment integrity violation';
    END IF;
END $$;

COMMIT;

SELECT
    clock_timestamp() AS verified_at_utc,
    (SELECT COUNT(*) FROM orders) AS orders,
    (SELECT COUNT(*) FROM order_items) AS order_items,
    (SELECT COUNT(*) FROM payments) AS payments;
