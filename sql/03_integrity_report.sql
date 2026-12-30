\set ON_ERROR_STOP on

BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

SET LOCAL TIME ZONE 'UTC';
SET LOCAL DateStyle = 'ISO, YMD';

WITH table_integrity AS (

    SELECT
        'customers' AS table_name,
        COUNT(*) AS row_count,
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY customer_id
            ), ''), 'UTF8'
        )), 'hex') AS checksum
    FROM customers t

    UNION ALL

    SELECT 'categories', COUNT(*),
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY category_id
            ), ''), 'UTF8'
        )), 'hex')
    FROM categories t

    UNION ALL

    SELECT 'products', COUNT(*),
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY product_id
            ), ''), 'UTF8'
        )), 'hex')
    FROM products t

    UNION ALL

    SELECT 'inventory', COUNT(*),
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY inventory_id
            ), ''), 'UTF8'
        )), 'hex')
    FROM inventory t

    UNION ALL

    SELECT 'orders', COUNT(*),
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY order_id
            ), ''), 'UTF8'
        )), 'hex')
    FROM orders t

    UNION ALL

    SELECT 'order_items', COUNT(*),
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY order_item_id
            ), ''), 'UTF8'
        )), 'hex')
    FROM order_items t

    UNION ALL

    SELECT 'payments', COUNT(*),
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY payment_id
            ), ''), 'UTF8'
        )), 'hex')
    FROM payments t

    UNION ALL

    SELECT 'inventory_movements', COUNT(*),
        encode(sha256(convert_to(
            COALESCE(string_agg(
                row_to_json(t)::text,
                E'\n' ORDER BY movement_id
            ), ''), 'UTF8'
        )), 'hex')
    FROM inventory_movements t

),

order_validation AS (
    SELECT
        o.order_id,
        o.total_amount,
        COUNT(oi.order_item_id) AS item_count,
        COALESCE(SUM(oi.line_total), 0) AS calculated_total
    FROM orders o
    LEFT JOIN order_items oi
        ON o.order_id = oi.order_id
    GROUP BY o.order_id, o.total_amount
),

inventory_validation AS (
    SELECT
        i.inventory_id,
        i.quantity,
        COALESCE(SUM(im.quantity_change), 0)
            AS calculated_quantity
    FROM inventory i
    LEFT JOIN inventory_movements im
        ON i.inventory_id = im.inventory_id
    GROUP BY i.inventory_id, i.quantity
)

SELECT jsonb_pretty(
    jsonb_build_object(

        'dataset', 'OMDRS',

        'captured_at_utc', transaction_timestamp(),

        'total_rows', (
            SELECT SUM(row_count)
            FROM table_integrity
        ),

        'tables', (
            SELECT jsonb_object_agg(
                table_name,
                jsonb_build_object(
                    'row_count', row_count,
                    'sha256', checksum
                )
            )
            FROM table_integrity
        ),

        'business_metrics', jsonb_build_object(

            'total_order_amount', (
                SELECT SUM(total_amount) FROM orders
            ),

            'total_order_item_amount', (
                SELECT SUM(line_total) FROM order_items
            ),

            'total_payment_amount', (
                SELECT SUM(amount) FROM payments
            ),

            'completed_payment_amount', (
                SELECT COALESCE(SUM(amount), 0)
                FROM payments
                WHERE payment_status = 'completed'
            ),

            'refunded_payment_amount', (
                SELECT COALESCE(SUM(amount), 0)
                FROM payments
                WHERE payment_status = 'refunded'
            ),

            'total_inventory_quantity', (
                SELECT SUM(quantity) FROM inventory
            ),

            'total_inventory_movement_quantity', (
                SELECT SUM(quantity_change)
                FROM inventory_movements
            )

        ),

        'integrity_violations', jsonb_build_object(

            'incorrect_order_item_count', (
                SELECT COUNT(*)
                FROM order_validation
                WHERE item_count <> 3
            ),

            'order_amount_mismatch', (
                SELECT COUNT(*)
                FROM order_validation
                WHERE total_amount <> calculated_total
            ),

            'payment_amount_mismatch', (
                SELECT COUNT(*)
                FROM orders o
                LEFT JOIN payments p
                    ON o.order_id = p.order_id
                WHERE p.payment_id IS NULL
                   OR p.amount <> o.total_amount
            ),

            'inventory_quantity_mismatch', (
                SELECT COUNT(*)
                FROM inventory_validation
                WHERE quantity <> calculated_quantity
            ),

            'negative_inventory', (
                SELECT COUNT(*)
                FROM inventory
                WHERE quantity < 0
            ),

            'products_without_inventory', (
                SELECT COUNT(*)
                FROM products p
                LEFT JOIN inventory i
                    ON p.product_id = i.product_id
                WHERE i.inventory_id IS NULL
            )

        )
    )
);

COMMIT;
