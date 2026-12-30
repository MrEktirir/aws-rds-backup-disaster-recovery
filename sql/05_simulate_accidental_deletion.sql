BEGIN;

-- Verify the expected pre-disaster state.
DO $$
BEGIN
    IF (SELECT COUNT(*) FROM orders) <> 50100
       OR (SELECT COUNT(*) FROM order_items) <> 150300
       OR (SELECT COUNT(*) FROM payments) <> 50100
    THEN
        RAISE EXCEPTION 'Unexpected pre-disaster state';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM orders
        WHERE order_id BETWEEN 49901 AND 50100
    ) <> 200 THEN
        RAISE EXCEPTION 'Unexpected deletion target';
    END IF;
END $$;

-- Capture the disaster start time.
SELECT
    'disaster_started_at_utc=' ||
    to_char(
        clock_timestamp() AT TIME ZONE 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
    );

-- Simulate accidental deletion.
DELETE FROM payments
WHERE order_id BETWEEN 49901 AND 50100;

DELETE FROM order_items
WHERE order_id BETWEEN 49901 AND 50100;

DELETE FROM orders
WHERE order_id BETWEEN 49901 AND 50100;

-- Verify the expected damage before committing.
DO $$
BEGIN
    IF (SELECT COUNT(*) FROM orders) <> 49900
       OR (SELECT COUNT(*) FROM order_items) <> 149700
       OR (SELECT COUNT(*) FROM payments) <> 49900
    THEN
        RAISE EXCEPTION 'Unexpected post-disaster state';
    END IF;
END $$;

COMMIT;

SELECT
    'disaster_committed_by_utc=' ||
    to_char(
        clock_timestamp() AT TIME ZONE 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
    );
