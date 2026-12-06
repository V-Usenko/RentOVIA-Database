-- =====================================================================
-- Генератор масштабного тестового набору даних для RentOVIA (PostgreSQL)
-- Призначення: тестування індексів через EXPLAIN (ANALYZE, BUFFERS)
-- на запитах з business_queries.sql та subrental.sql.
--
-- УВАГА: ВИДАЛЯЄ всі наявні дані у 10 таблицях і перезаписує їх.
-- Запускати лише у тестовій / навчальній базі!
-- =====================================================================

BEGIN;

-- ============================================================
-- 0. ОЧИЩЕННЯ ТАБЛИЦЬ
-- ============================================================

TRUNCATE TABLE
    equipment_events,
    asset_allocations,
    reservation_items,
    partner_rentals,
    reservations,
    equipment_assets,
    partners,
    equipment_types,
    employees,
    customers
RESTART IDENTITY;


-- ============================================================
-- 1. CUSTOMERS: 15 000
-- ============================================================

INSERT INTO customers (
    customer_id, full_name, email, phone, created_at
)
SELECT
    g,
    'Customer ' || g,
    'customer' || g || '@example.com',
    '+380' || lpad(g::text, 9, '0'),
    TIMESTAMPTZ '2025-01-01 09:00+02'
        + floor(random() * 700)::int * INTERVAL '1 day'
FROM generate_series(1, 15000) AS g;


-- ============================================================
-- 2. EMPLOYEES: 120
-- ============================================================

INSERT INTO employees (
    employee_id, full_name, email, phone, role, is_active
)
SELECT
    g,
    'Employee ' || g,
    'employee' || g || '@rentovia.example.com',
    '+380' || lpad((g + 200000)::text, 9, '0'),
    (ARRAY['manager', 'warehouse', 'technician'])
        [1 + (g % 3)],
    g % 10 <> 0
FROM generate_series(1, 120) AS g;


-- ============================================================
-- 3. EQUIPMENT TYPES: 40
-- ============================================================

INSERT INTO equipment_types (
    equipment_id, name, category, description, daily_rate
)
SELECT
    g,
    'Equipment type ' || g,
    (ARRAY[
        'Construction',
        'Power tools',
        'Energy',
        'Transport',
        'Other'
    ])[1 + ((g - 1) % 5)],
    'Description for equipment type ' || g,
    round((100 + random() * 1900)::numeric, 2)
FROM generate_series(1, 40) AS g;


-- ============================================================
-- 4. PARTNERS: 150
-- ============================================================

INSERT INTO partners (
    partner_id, name, email, phone, address, is_active
)
SELECT
    g,
    'Partner ' || g,
    'partner' || g || '@example.com',
    '+380' || lpad((g + 300000)::text, 9, '0'),
    CASE
        WHEN g % 5 = 0 THEN NULL
        ELSE 'Address ' || g || ', Kyiv'
    END,
    g % 10 <> 0
FROM generate_series(1, 150) AS g;


-- ============================================================
-- 5. EQUIPMENT ASSETS: 4 000
-- 100 assets for each equipment type.
-- 5% are unavailable.
-- 20% belong to partners.
-- ============================================================

INSERT INTO equipment_assets (
    asset_id,
    equipment_id,
    serial_number,
    inventory_code,
    is_available,
    ownership_type
)
SELECT
    g,
    ((g - 1) % 40) + 1,
    'SN-' || lpad(g::text, 6, '0'),
    'INV-' || lpad(g::text, 6, '0'),
    g % 20 <> 0,
    CASE
        WHEN g % 5 = 0 THEN 'partner'
        ELSE 'owned'
    END
FROM generate_series(1, 4000) AS g;


-- ============================================================
-- 6. PARTNER RENTALS: 3 500
-- Only available partner-owned assets.
-- All contracts are historical and returned.
-- No overlap between contracts for the same asset.
-- ============================================================

INSERT INTO partner_rentals (
    partner_rental_id,
    partner_id,
    asset_id,
    start_date,
    end_date,
    status,
    returned_at
)
SELECT
    g,
    1 + floor(random() * 150)::int,

    ((k / 3) * 20 + ((k % 3) + 1) * 5),

    TIMESTAMPTZ '2025-01-01 09:00+02'
        + cycle_no * INTERVAL '10 days'
        + (k % 3) * INTERVAL '1 day',

    TIMESTAMPTZ '2025-01-01 09:00+02'
        + cycle_no * INTERVAL '10 days'
        + (k % 3) * INTERVAL '1 day'
        + INTERVAL '5 days',

    'returned',

    TIMESTAMPTZ '2025-01-01 09:00+02'
        + cycle_no * INTERVAL '10 days'
        + (k % 3) * INTERVAL '1 day'
        + INTERVAL '4 days'

FROM (
    SELECT
        g,
        ((g - 1) % 600)::int AS k,
        ((g - 1) / 600)::int AS cycle_no
    FROM generate_series(1, 3500) AS g
) AS rentals;

-- Перші 600 договорів робимо активними.
-- Вони покривають період генерації бронювань.

UPDATE partner_rentals
SET
    partner_id = 1,
    status = 'active',
    returned_at = NULL,
    start_date = TIMESTAMPTZ '2026-09-01 09:00+02',
    end_date = TIMESTAMPTZ '2027-02-01 09:00+02'
WHERE partner_rental_id BETWEEN 1 AND 600;

-- ============================================================
-- 7. RESERVATIONS: 38 000
--
-- Each available asset receives 10 reservations.
-- Reservations for the same asset do not overlap.
-- Duration: 1-4 days.
-- Gap between starts: 7 days.
-- ============================================================

CREATE TEMP TABLE reservation_work
ON COMMIT DROP AS

WITH asset_list AS (
    SELECT
        asset_id,
        equipment_id,
        row_number() OVER (ORDER BY asset_id)::int AS asset_rank
    FROM equipment_assets
    WHERE is_available = TRUE
),

raw_data AS (
    SELECT
        ((a.asset_rank - 1) * 10 + b.booking_no)::int
            AS reservation_id,

        a.asset_id,
        a.equipment_id,

        (floor(random() * 15000)::int + 1)
            AS customer_id,

        TIMESTAMPTZ '2026-10-01 09:00+02'
            + (
                (b.booking_no - 1) * 7
                + (a.asset_rank % 20)
              ) * INTERVAL '1 day'
            AS start_date,

        (1 + floor(random() * 4)::int)
            AS duration_days,

        random() AS status_random,
        random() AS request_random,

        (1 + floor(random() * 30)::int)
            AS created_days_ago

    FROM asset_list a
    CROSS JOIN generate_series(1, 10) AS b(booking_no)
),

dated_data AS (
    SELECT
        *,
        start_date + duration_days * INTERVAL '1 day'
            AS end_date
    FROM raw_data
),

status_data AS (
    SELECT
        *,
        CASE
            WHEN status_random < 0.05
                THEN 'cancelled'

            WHEN start_date >
                TIMESTAMPTZ '2026-12-04 08:00+02'
                    + INTERVAL '10 days'
                AND request_random < 0.25
                THEN 'requested'

            WHEN start_date >
                TIMESTAMPTZ '2026-12-04 08:00+02'
                THEN 'confirmed'

            WHEN end_date >
                TIMESTAMPTZ '2026-12-04 08:00+02'
                THEN 'active'

            ELSE 'completed'
        END AS reservation_status
    FROM dated_data
)

SELECT
    reservation_id,
    customer_id,
    asset_id,
    equipment_id,
    start_date,
    end_date,

    start_date - created_days_ago * INTERVAL '1 day'
        AS created_at,

    reservation_status AS status,

    CASE
        WHEN reservation_status = 'requested'
            THEN NULL
        ELSE 1 + floor(random() * 120)::int
    END AS employee_id,

    CASE
        WHEN reservation_status = 'cancelled'
            THEN 1 + floor(random() * 120)::int
        ELSE NULL
    END AS cancelled_by

FROM status_data;


-- ============================================================
-- 8. INSERT RESERVATIONS
-- ============================================================

INSERT INTO reservations (
    reservation_id,
    customer_id,
    employee_id,
    start_date,
    end_date,
    created_at,
    status,
    cancelled_by
)
SELECT
    reservation_id,
    customer_id,
    employee_id,
    start_date,
    end_date,
    created_at,
    status,
    cancelled_by
FROM reservation_work;


-- ============================================================
-- 9. RESERVATION ITEMS
-- One equipment item per reservation.
-- ============================================================

INSERT INTO reservation_items (
    reservation_id,
    equipment_id,
    quantity
)
SELECT
    reservation_id,
    equipment_id,
    1
FROM reservation_work;


-- ============================================================
-- 10. ASSET ALLOCATIONS
--
-- requested: no allocation
-- confirmed: allocated
-- active: issued
-- completed: inspected
-- cancelled: released
-- ============================================================

CREATE TEMP TABLE allocation_work
ON COMMIT DROP AS

SELECT
    row_number() OVER (
        ORDER BY reservation_id
    )::int AS allocation_id,

    reservation_id,
    asset_id,

    COALESCE(employee_id, 1)::int AS employee_id,

    start_date,
    end_date,

    status AS reservation_status,

    CASE status
        WHEN 'completed' THEN 'inspected'
        WHEN 'active' THEN 'issued'
        WHEN 'confirmed' THEN 'allocated'
        WHEN 'cancelled' THEN 'released'
    END AS allocation_status

FROM reservation_work
WHERE status <> 'requested';


INSERT INTO asset_allocations (
    allocation_id,
    reservation_id,
    asset_id,
    employee_id,
    allocated_at,
    status
)
SELECT
    allocation_id,
    reservation_id,
    asset_id,
    employee_id,
    start_date - INTERVAL '1 day',
    allocation_status
FROM allocation_work;


-- ============================================================
-- 11. EQUIPMENT EVENTS
--
-- completed: issue -> return -> inspection
-- active: issue
-- confirmed: no events yet
-- cancelled: no events
-- ============================================================

CREATE TEMP TABLE event_work
ON COMMIT DROP AS

WITH event_rows AS (

    -- ISSUE

    SELECT
        allocation_id,
        1 AS event_order,
        employee_id,
        'issue'::text AS event_type,
        start_date + INTERVAL '10 minutes' AS event_at,
        'good'::text AS condition_status,
        NULL::text AS notes

    FROM allocation_work
    WHERE reservation_status IN ('completed', 'active')


    UNION ALL


    -- RETURN

    SELECT
        allocation_id,
        2 AS event_order,
        employee_id,
        'return'::text,
        end_date - INTERVAL '30 minutes',

        CASE
            WHEN allocation_id % 37 = 0 THEN 'damaged'
            ELSE 'good'
        END,

        CASE
            WHEN allocation_id % 37 = 0
                THEN 'Damage detected during return'
            ELSE NULL
        END

    FROM allocation_work
    WHERE reservation_status = 'completed'


    UNION ALL


    -- INSPECTION

    SELECT
        allocation_id,
        3 AS event_order,
        employee_id,
        'inspection'::text,
        end_date - INTERVAL '10 minutes',

        CASE
            WHEN allocation_id % 37 = 0 THEN 'damaged'
            ELSE 'good'
        END,

        CASE
            WHEN allocation_id % 37 = 0
                THEN 'Equipment requires repair'
            ELSE 'Equipment inspected successfully'
        END

    FROM allocation_work
    WHERE reservation_status = 'completed'
)

SELECT
    row_number() OVER (
        ORDER BY allocation_id, event_order
    )::int AS event_id,

    allocation_id,
    employee_id,
    event_type,
    event_at,
    condition_status,
    notes

FROM event_rows;


INSERT INTO equipment_events (
    event_id,
    allocation_id,
    employee_id,
    event_type,
    event_at,
    condition_status,
    notes
)
SELECT
    event_id,
    allocation_id,
    employee_id,
    event_type,
    event_at,
    condition_status,
    notes
FROM event_work;


-- ============================================================
-- 12. ANALYZE
-- Update statistics for query planning.
-- ============================================================

ANALYZE customers;
ANALYZE employees;
ANALYZE equipment_types;
ANALYZE equipment_assets;
ANALYZE reservations;
ANALYZE reservation_items;
ANALYZE asset_allocations;
ANALYZE equipment_events;
ANALYZE partners;
ANALYZE partner_rentals;


-- ============================================================
-- 13. VALIDATION
-- ============================================================

-- Number of rows in each table

SELECT 'customers' AS table_name, COUNT(*) AS row_count
FROM customers

UNION ALL

SELECT 'employees', COUNT(*) FROM employees

UNION ALL

SELECT 'equipment_types', COUNT(*) FROM equipment_types

UNION ALL

SELECT 'equipment_assets', COUNT(*) FROM equipment_assets

UNION ALL

SELECT 'partners', COUNT(*) FROM partners

UNION ALL

SELECT 'partner_rentals', COUNT(*) FROM partner_rentals

UNION ALL

SELECT 'reservations', COUNT(*) FROM reservations

UNION ALL

SELECT 'reservation_items', COUNT(*) FROM reservation_items

UNION ALL

SELECT 'asset_allocations', COUNT(*) FROM asset_allocations

UNION ALL

SELECT 'equipment_events', COUNT(*) FROM equipment_events;


-- Check 1: overlapping allocations for the same asset.
-- Released allocations are excluded.

SELECT COUNT(*) AS overlapping_allocations
FROM asset_allocations a1
JOIN reservations r1
    ON r1.reservation_id = a1.reservation_id
JOIN asset_allocations a2
    ON a2.asset_id = a1.asset_id
   AND a2.allocation_id > a1.allocation_id
JOIN reservations r2
    ON r2.reservation_id = a2.reservation_id
WHERE a1.status <> 'released'
  AND a2.status <> 'released'
  AND r1.start_date < r2.end_date
  AND r1.end_date > r2.start_date;


-- Check 2: allocations of unavailable equipment.

SELECT COUNT(*) AS unavailable_asset_allocations
FROM asset_allocations aa
JOIN equipment_assets ea
    ON ea.asset_id = aa.asset_id
WHERE ea.is_available = FALSE;


-- Check 3: overlap with partner rentals.

SELECT COUNT(*) AS partner_rental_conflicts
FROM asset_allocations aa
JOIN reservations r
    ON r.reservation_id = aa.reservation_id
JOIN partner_rentals pr
    ON pr.asset_id = aa.asset_id
WHERE aa.status <> 'released'
  AND pr.status <> 'cancelled'
  AND pr.start_date < r.end_date
  AND COALESCE(pr.returned_at, pr.end_date) > r.start_date;


COMMIT;
