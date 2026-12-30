import csv
import hashlib
import json
import random

from collections import defaultdict
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path


# ============================================================
# 1. Configuration
# ============================================================

SEED = 42
rng = random.Random(SEED)

DATA_DIR = Path(__file__).resolve().parent.parent / "data"
DATA_DIR.mkdir(parents=True, exist_ok=True)

BASE_DATE = datetime(2026, 1, 1, tzinfo=timezone.utc)

EXPECTED_COUNTS = {
    "customers": 10_000,
    "categories": 50,
    "products": 5_000,
    "inventory": 5_000,
    "orders": 50_000,
    "order_items": 150_000,
    "payments": 50_000,
    "inventory_movements": 29_950,
}

manifest = {}


# ============================================================
# 2. Helper Functions
# ============================================================

def timestamp(days=0, seconds=0):
    return (
        BASE_DATE
        + timedelta(days=days, seconds=seconds)
    ).isoformat()


def money(cents):
    return Decimal(cents) / Decimal("100")


def write_csv(table, columns, rows):
    path = DATA_DIR / f"{table}.csv"
    count = 0

    with path.open("w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file)
        writer.writerow(columns)

        for row in rows:
            writer.writerow(row)
            count += 1

    expected = EXPECTED_COUNTS[table]

    if count != expected:
        raise ValueError(
            f"{table}: expected {expected}, got {count}"
        )

    digest = hashlib.sha256()

    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(65536), b""):
            digest.update(chunk)

    manifest[table] = {
        "file": path.name,
        "rows": count,
        "size_bytes": path.stat().st_size,
        "sha256": digest.hexdigest(),
    }

    print(f"{table:24} {count:>10,} rows | PASS")


# ============================================================
# 3. Customers
# ============================================================

countries = [
    "Germany",
    "Türkiye",
    "France",
    "United Kingdom",
    "Netherlands",
    "Italy",
    "Spain",
]

customers = (
    (
        customer_id,
        f"FirstName{customer_id}",
        f"LastName{customer_id}",
        f"customer{customer_id}@example.com",
        rng.choice(countries),
        timestamp(days=-rng.randint(1, 365)),
    )
    for customer_id in range(1, 10_001)
)

write_csv(
    "customers",
    [
        "customer_id",
        "first_name",
        "last_name",
        "email",
        "country",
        "created_at",
    ],
    customers,
)


# ============================================================
# 4. Categories
# ============================================================

categories = (
    (category_id, f"Category {category_id:02d}")
    for category_id in range(1, 51)
)

write_csv(
    "categories",
    ["category_id", "category_name"],
    categories,
)


# ============================================================
# 5. Products
# ============================================================

product_prices = {}
products = []

for product_id in range(1, 5_001):
    category_id = ((product_id - 1) % 50) + 1
    unit_price = money(rng.randint(500, 100_000))

    product_prices[product_id] = unit_price

    products.append(
        (
            product_id,
            category_id,
            f"SKU-{product_id:06d}",
            f"Product {product_id:06d}",
            unit_price,
            timestamp(days=-rng.randint(1, 180)),
        )
    )

write_csv(
    "products",
    [
        "product_id",
        "category_id",
        "sku",
        "product_name",
        "unit_price",
        "created_at",
    ],
    products,
)


# ============================================================
# 6. Inventory Movements
# ============================================================

inventory_quantities = defaultdict(int)
inventory_last_updated = {}
movements = []
movement_id = 0

# Initial inbound stock for every product.
for inventory_id in range(1, 5_001):
    movement_id += 1
    quantity = rng.randint(500, 2_000)
    movement_date = timestamp(days=0)

    inventory_quantities[inventory_id] += quantity
    inventory_last_updated[inventory_id] = movement_date

    movements.append(
        (
            movement_id,
            inventory_id,
            "inbound",
            quantity,
            movement_date,
        )
    )

# Generate remaining movements.
for i in range(24_950):
    movement_id += 1

    inventory_id = rng.randint(1, 5_000)
    current_quantity = inventory_quantities[inventory_id]

    movement_type = rng.choice(
        ["inbound", "outbound", "adjustment"]
    )

    if movement_type == "inbound":
        quantity_change = rng.randint(1, 100)

    elif movement_type == "outbound":
        if current_quantity == 0:
            movement_type = "inbound"
            quantity_change = rng.randint(1, 100)
        else:
            quantity_change = -rng.randint(
                1, min(current_quantity, 50)
            )

    else:
        quantity_change = rng.randint(1, 20)

        if current_quantity >= quantity_change:
            quantity_change *= rng.choice([-1, 1])

    movement_date = timestamp(
        days=1,
        seconds=i * 600,
    )

    inventory_quantities[inventory_id] += quantity_change
    inventory_last_updated[inventory_id] = movement_date

    movements.append(
        (
            movement_id,
            inventory_id,
            movement_type,
            quantity_change,
            movement_date,
        )
    )

write_csv(
    "inventory_movements",
    [
        "movement_id",
        "inventory_id",
        "movement_type",
        "quantity_change",
        "movement_date",
    ],
    movements,
)


# ============================================================
# 7. Inventory
# ============================================================

inventory = (
    (
        inventory_id,
        inventory_id,
        inventory_quantities[inventory_id],
        inventory_last_updated[inventory_id],
    )
    for inventory_id in range(1, 5_001)
)

write_csv(
    "inventory",
    [
        "inventory_id",
        "product_id",
        "quantity",
        "updated_at",
    ],
    inventory,
)


# ============================================================
# 8. Orders, Order Items and Payments
# ============================================================

orders = []
order_items = []
payments = []

order_item_id = 0

order_statuses = [
    "pending",
    "confirmed",
    "shipped",
    "delivered",
    "cancelled",
]

payment_methods = [
    "credit_card",
    "debit_card",
    "bank_transfer",
]

payment_status_mapping = {
    "pending": "pending",
    "confirmed": "completed",
    "shipped": "completed",
    "delivered": "completed",
    "cancelled": "refunded",
}

for order_id in range(1, 50_001):
    customer_id = rng.randint(1, 10_000)

    order_date = BASE_DATE + timedelta(
        days=rng.randint(1, 330),
        seconds=rng.randint(0, 86_399),
    )

    status = rng.choice(order_statuses)
    total_amount = Decimal("0.00")

    # Exactly three distinct products per order.
    selected_products = rng.sample(
        range(1, 5_001), 3
    )

    for product_id in selected_products:
        order_item_id += 1

        quantity = rng.randint(1, 5)
        unit_price = product_prices[product_id]

        total_amount += quantity * unit_price

        order_items.append(
            (
                order_item_id,
                order_id,
                product_id,
                quantity,
                unit_price,
            )
        )

    orders.append(
        (
            order_id,
            customer_id,
            order_date.isoformat(),
            status,
            total_amount,
        )
    )

    payment_date = order_date + timedelta(
        seconds=rng.randint(1, 3600)
    )

    payments.append(
        (
            order_id,
            order_id,
            rng.choice(payment_methods),
            payment_status_mapping[status],
            total_amount,
            payment_date.isoformat(),
        )
    )


# ============================================================
# 9. Write Transactional Data
# ============================================================

write_csv(
    "order_items",
    [
        "order_item_id",
        "order_id",
        "product_id",
        "quantity",
        "unit_price",
    ],
    order_items,
)

write_csv(
    "orders",
    [
        "order_id",
        "customer_id",
        "order_date",
        "status",
        "total_amount",
    ],
    orders,
)

write_csv(
    "payments",
    [
        "payment_id",
        "order_id",
        "payment_method",
        "payment_status",
        "amount",
        "payment_date",
    ],
    payments,
)


# ============================================================
# 10. Business Integrity Validation
# ============================================================

order_totals = defaultdict(lambda: Decimal("0.00"))
order_item_counts = defaultdict(int)

for _, order_id, _, quantity, unit_price in order_items:
    order_totals[order_id] += quantity * unit_price
    order_item_counts[order_id] += 1

for order in orders:
    order_id = order[0]
    total_amount = order[4]

    if order_item_counts[order_id] != 3:
        raise ValueError(f"Invalid item count: {order_id}")

    if order_totals[order_id] != total_amount:
        raise ValueError(f"Order total mismatch: {order_id}")

payment_amounts = {
    payment[1]: payment[4]
    for payment in payments
}

for order in orders:
    if payment_amounts[order[0]] != order[4]:
        raise ValueError(f"Payment mismatch: {order[0]}")

if any(qty < 0 for qty in inventory_quantities.values()):
    raise ValueError("Negative inventory detected")

total_rows = sum(
    item["rows"] for item in manifest.values()
)

if total_rows != 300_000:
    raise ValueError(f"Invalid total row count: {total_rows}")


# ============================================================
# 11. Dataset Manifest
# ============================================================

dataset_manifest = {
    "dataset": "OMDRS",
    "seed": SEED,
    "synthetic_data": True,
    "total_tables": len(manifest),
    "total_rows": total_rows,
    "business_validation": {
        "three_items_per_order": True,
        "order_totals_match_items": True,
        "payment_amounts_match_orders": True,
        "non_negative_inventory": True,
    },
    "tables": manifest,
}

manifest_path = DATA_DIR / "manifest.json"

manifest_path.write_text(
    json.dumps(dataset_manifest, indent=2),
    encoding="utf-8",
)

print()
print("=" * 60)
print(f"TOTAL TABLES : {len(manifest)}")
print(f"TOTAL ROWS   : {total_rows:,}")
print(f"RANDOM SEED  : {SEED}")
print("BUSINESS VALIDATION : PASS")
print("DATA_GENERATION_PASS")
print("=" * 60)
