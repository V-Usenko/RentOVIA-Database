-- =====================================================================
-- Генератор масштабного тестового набору даних для RentOVIA (PostgreSQL)
-- Призначення: тестування індексів через EXPLAIN (ANALYZE, BUFFERS)
-- на запитах з business_queries.sql та subrental.sql.
--
-- УВАГА: ВИДАЛЯЄ всі наявні дані у 10 таблицях і перезаписує їх.
-- Запускати лише у тестовій / навчальній базі!
-- =====================================================================

BEGIN;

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

-- ---------------------------------------------------------------------
-- 1. Customers (15 000)
-- ---------------------------------------------------------------------
INSERT INTO customers (customer_id, full_name, email, phone, created_at)
SELECT
    g AS customer_id,
    CASE
        WHEN g % 12 = 0 THEN 'ТОВ "БудСервіс ' || g || '"'
        WHEN g % 12 = 6 THEN 'ПП "ТехноСхід ' || g || '"'
        ELSE
            (ARRAY[
                'Олена', 'Андрій', 'Ірина', 'Тарас', 'Марія', 'Павло',
                'Сергій', 'Наталія', 'Дмитро', 'Анна', 'Максим', 'Юлія'
            ])[1 + (g % 12)]
            || ' ' ||
            (ARRAY[
                'Коваль', 'Мельник', 'Шевчук', 'Бондар', 'Ткаченко', 'Кравець',
                'Олійник', 'Гнатюк', 'Савченко', 'Руденко', 'Мороз', 'Лисенко'
            ])[1 + ((g * 7) % 12)]
    END AS full_name,
    'customer_' || g || '@example.com' AS email,
    '+38050' || LPAD((1000000 + (g * 7919) % 8999999)::text, 7, '0') AS phone,
    TIMESTAMPTZ '2025-06-01 09:00+02'
        + ((g * 37) % 550) * INTERVAL '1 day'
        + ((g * 13) % 12) * INTERVAL '1 hour' AS created_at
FROM generate_series(1, 15000) AS g;

-- ---------------------------------------------------------------------
-- 2. Employees (120)
-- ---------------------------------------------------------------------
INSERT INTO employees (employee_id, full_name, email, phone, role, is_active)
SELECT
    g AS employee_id,
    (ARRAY[
        'Марія', 'Павло', 'Сергій', 'Наталія', 'Олег', 'Вікторія',
        'Артем', 'Катерина', 'Богдан', 'Іван'
    ])[1 + (g % 10)]
    || ' ' ||
    (ARRAY[
        'Ткаченко', 'Кравець', 'Олійник', 'Гнатюк', 'Поліщук',
        'Клименко', 'Павленко', 'Кравченко', 'Марченко', 'Коваленко'
    ])[1 + ((g * 3) % 10)]
    || ' #' || g AS full_name,
    'emp_' || g || '@rentovia.example.com' AS email,
    '+38067' || LPAD((2000000 + g * 137)::text, 7, '0') AS phone,
    (ARRAY['manager', 'warehouse', 'technician', 'coordinator'])[1 + (g % 4)] AS role,
    CASE WHEN g % 9 = 0 THEN FALSE ELSE TRUE END AS is_active
FROM generate_series(1, 120) AS g;

-- ---------------------------------------------------------------------
-- 3. Equipment Types (40)
-- ---------------------------------------------------------------------
INSERT INTO equipment_types (equipment_id, name, category, description, daily_rate)
SELECT
    g AS equipment_id,
    (ARRAY[
        'Віброплита', 'Перфоратор', 'Генератор', 'Бетонозмішувач',
        'Відбійний молоток', 'Штроборіз', 'Лазерний нівелір', 'Компресор',
        'Зварювальний апарат', 'Мотопомпа', 'Теплова гармата', 'Риштування будівельне'
    ])[1 + ((g - 1) % 12)] || ' Модель-' || g AS name,
    (ARRAY[
        'Ущільнення', 'Електроінструмент', 'Енергозабезпечення', 'Бетонні роботи',
        'Демонтаж', 'Вимірювання', 'Пневматика', 'Опалення та висота'
    ])[1 + ((g - 1) % 8)] AS category,
    CASE
        WHEN g % 5 = 0 THEN NULL
        ELSE 'Професійне обладнання для оренди, серія #' || g
    END AS description,
    (250 + ((g * 85) % 1950) + ((g % 4) * 50))::numeric(10,2) AS daily_rate
FROM generate_series(1, 40) AS g;

-- ---------------------------------------------------------------------
-- 4. Partners (150)
-- ---------------------------------------------------------------------
INSERT INTO partners (partner_id, name, email, phone, address, is_active)
SELECT
    g AS partner_id,
    'ПартнерПрокат #' || g AS name,
    'partner_' || g || '@partners.example.com' AS email,
    '+38063' || LPAD((3000000 + g * 211)::text, 7, '0') AS phone,
    CASE
        WHEN g % 6 = 0 THEN NULL
        ELSE 'м. Київ, вул. Промислова, ' || (1 + (g % 180))
    END AS address,
    CASE WHEN g % 8 = 0 THEN FALSE ELSE TRUE END AS is_active
FROM generate_series(1, 150) AS g;

-- ---------------------------------------------------------------------
-- 5. Equipment Assets (4 000)
-- ---------------------------------------------------------------------
INSERT INTO equipment_assets
    (asset_id, equipment_id, serial_number, inventory_code, is_available, ownership_type)
SELECT
    g AS asset_id,
    CASE
        WHEN g <= 250 THEN 1
        ELSE 1 + ((g * 13 + (g / 100)) % 40)
    END AS equipment_id,
    'SN-' || LPAD(g::text, 6, '0') AS serial_number,
    'INV-' || LPAD(g::text, 6, '0') AS inventory_code,
    CASE WHEN g % 15 = 0 THEN FALSE ELSE TRUE END AS is_available,
    CASE WHEN g % 6 = 0 THEN 'partner' ELSE 'owned' END AS ownership_type
FROM generate_series(1, 4000) AS g;

-- ---------------------------------------------------------------------
-- 6. Partner Rentals (3 500)
-- ---------------------------------------------------------------------
WITH pr_base AS (
    SELECT
        g AS partner_rental_id,
        1 + ((g * 7) % 150) AS partner_id,
        CASE
            WHEN g <= 2800 THEN ((1 + ((g * 6) % 3996)) / 6) * 6 + 6
            ELSE 1 + ((g * 19) % 4000)
        END AS asset_id,
        CASE
            WHEN g % 4 = 0 THEN TIMESTAMPTZ '2026-11-25 08:00+02' + ((g % 10)) * INTERVAL '1 day'
            WHEN g % 4 = 1 THEN TIMESTAMPTZ '2026-12-01 08:00+02' + ((g % 15)) * INTERVAL '1 day'
            WHEN g % 4 = 2 THEN TIMESTAMPTZ '2026-08-01 08:00+02' + ((g % 90)) * INTERVAL '1 day'
            ELSE TIMESTAMPTZ '2026-12-14 08:00+02' + ((g % 25)) * INTERVAL '1 day'
        END AS start_date,
        (3 + (g % 21)) * INTERVAL '1 day' + INTERVAL '9 hours' AS duration,
        CASE
            WHEN g % 10 = 0 THEN 'cancelled'
            WHEN g % 4 = 2 THEN 'returned'
            ELSE 'active'
        END AS status
    FROM generate_series(1, 3500) AS g
)
INSERT INTO partner_rentals
    (partner_rental_id, partner_id, asset_id, start_date, end_date, status, returned_at)
SELECT
    partner_rental_id,
    partner_id,
    asset_id,
    start_date,
    start_date + duration AS end_date,
    status,
    CASE
        WHEN status = 'returned' THEN start_date + (duration * 0.8)
        ELSE NULL
    END AS returned_at
FROM pr_base;

-- ---------------------------------------------------------------------
-- 7. Reservations (40 000)
-- ---------------------------------------------------------------------
INSERT INTO reservations
    (reservation_id, customer_id, employee_id, start_date, end_date,
     created_at, status, cancelled_by)
SELECT
    g AS reservation_id,
    1 + ((g * 29) % 15000) AS customer_id,
    CASE
        WHEN g % 14 = 0 THEN NULL
        ELSE 1 + ((g * 11) % 120)
    END AS employee_id,
    CASE
        WHEN g % 65 = 0 THEN
            TIMESTAMPTZ '2026-12-04 08:00+02' + ((g * 7) % 720) * INTERVAL '1 minute'
        WHEN g % 16 = 0 THEN
            TIMESTAMPTZ '2026-12-08 09:00+02' + ((g * 19) % 120) * INTERVAL '1 hour'
        WHEN g % 3 = 0 THEN
            TIMESTAMPTZ '2026-11-15 09:00+02' + ((g * 23) % 450) * INTERVAL '1 hour'
        ELSE
            TIMESTAMPTZ '2026-07-01 09:00+02' + ((g * 41) % 3800) * INTERVAL '1 hour'
    END AS start_date,
    CASE
        WHEN g % 65 = 0 THEN
            TIMESTAMPTZ '2026-12-04 08:00+02' + ((g * 7) % 720) * INTERVAL '1 minute'
            + (1 + (g % 5)) * INTERVAL '1 day'
        WHEN g % 16 = 0 THEN
            TIMESTAMPTZ '2026-12-08 09:00+02' + ((g * 19) % 120) * INTERVAL '1 hour'
            + (24 + (g % 96)) * INTERVAL '1 hour'
        WHEN g % 3 = 0 THEN
            TIMESTAMPTZ '2026-11-15 09:00+02' + ((g * 23) % 450) * INTERVAL '1 hour'
            + (12 + (g % 72)) * INTERVAL '1 hour'
        ELSE
            TIMESTAMPTZ '2026-07-01 09:00+02' + ((g * 41) % 3800) * INTERVAL '1 hour'
            + (24 + (g % 120)) * INTERVAL '1 hour'
    END AS end_date,
    CASE
        WHEN g % 3 = 0 THEN
            TIMESTAMPTZ '2026-11-01 00:00+02' + ((g * 31) % 43200) * INTERVAL '1 minute'
        ELSE
            TIMESTAMPTZ '2026-06-20 08:00+02' + ((g * 53) % 240000) * INTERVAL '1 minute'
    END AS created_at,
    CASE
        WHEN g % 14 = 0 THEN 'requested'
        WHEN g % 9 = 0 THEN 'cancelled'
        WHEN g % 65 = 0 THEN CASE WHEN g % 2 = 0 THEN 'confirmed' ELSE 'active' END
        WHEN g % 5 = 0 THEN 'active'
        WHEN g % 2 = 0 THEN 'completed'
        ELSE 'confirmed'
    END AS status,
    CASE
        WHEN g % 9 = 0 AND g % 14 <> 0 THEN 1 + ((g * 5) % 120)
        ELSE NULL
    END AS cancelled_by
FROM generate_series(1, 40000) AS g;

-- ---------------------------------------------------------------------
-- 8. Reservation Items (~72 000 рядків)
-- ---------------------------------------------------------------------
INSERT INTO reservation_items (reservation_id, equipment_id, quantity)
SELECT
    r.reservation_id,
    eq.equipment_id,
    1 + ((r.reservation_id + eq.equipment_id) % 4) AS quantity
FROM reservations AS r
CROSS JOIN LATERAL (
    SELECT DISTINCT (1 + ((r.reservation_id * 11 + k * 7) % 40)) AS equipment_id
    FROM generate_series(1, CASE WHEN r.reservation_id % 4 = 0 THEN 3 ELSE 2 END) AS k
) AS eq;

-- ---------------------------------------------------------------------
-- 9. Asset Allocations (~54 000 рядків)
-- ---------------------------------------------------------------------
INSERT INTO asset_allocations
    (allocation_id, reservation_id, asset_id, employee_id, allocated_at, status)
SELECT
    row_number() OVER (ORDER BY r.reservation_id, ri.equipment_id, s) AS allocation_id,
    r.reservation_id,
    ea.asset_id,
    COALESCE(r.employee_id, 1 + (r.reservation_id % 120)) AS employee_id,
    r.created_at + INTERVAL '30 minutes' AS allocated_at,
    CASE
        WHEN r.status = 'cancelled' THEN 'released'
        WHEN r.status = 'completed' THEN 'inspected'
        WHEN r.status = 'confirmed' THEN 'allocated'
        WHEN r.status = 'active' AND r.reservation_id % 7 = 0 THEN 'returned'
        WHEN r.status = 'active' AND r.reservation_id % 11 = 0 THEN 'inspected'
        ELSE 'issued'
    END AS status
FROM reservations AS r
JOIN reservation_items AS ri
    ON ri.reservation_id = r.reservation_id
CROSS JOIN generate_series(1, CASE WHEN ri.quantity > 2 THEN 2 ELSE 1 END) AS s
JOIN LATERAL (
    SELECT asset_id
    FROM equipment_assets
    WHERE equipment_id = ri.equipment_id
    ORDER BY ((r.reservation_id * 17 + s * 31) % 4000), asset_id
    LIMIT 1
) AS ea ON TRUE
WHERE r.status <> 'requested';

-- ---------------------------------------------------------------------
-- 10. Equipment Events (~95 000 рядків)
-- ---------------------------------------------------------------------
WITH alloc_base AS (
    SELECT
        aa.allocation_id,
        aa.reservation_id,
        aa.employee_id,
        aa.status AS alloc_status,
        r.start_date,
        r.end_date
    FROM asset_allocations AS aa
    JOIN reservations AS r ON r.reservation_id = aa.reservation_id
    WHERE aa.status IN ('issued', 'returned', 'inspected')
),
events_expanded AS (
    SELECT
        ab.allocation_id,
        ab.employee_id,
        'issue'::text AS event_type,
        ab.start_date + INTERVAL '10 minutes' AS event_at,
        'good'::text AS condition_status,
        NULL::text AS notes,
        1 AS ord
    FROM alloc_base AS ab

    UNION ALL

    SELECT
        ab.allocation_id,
        ab.employee_id,
        'return'::text AS event_type,
        CASE
            WHEN ab.allocation_id % 13 = 0 THEN ab.end_date + INTERVAL '16 hours'
            ELSE GREATEST(ab.start_date + INTERVAL '1 hour', ab.end_date - INTERVAL '1 hour')
        END AS event_at,
        CASE
            WHEN ab.allocation_id % 19 = 0 THEN 'damaged'
            WHEN ab.allocation_id % 5 = 0 THEN NULL
            ELSE 'good'
        END AS condition_status,
        CASE
            WHEN ab.allocation_id % 19 = 0 THEN 'Помічено знос / пошкодження при поверненні'
            WHEN ab.allocation_id % 13 = 0 THEN 'Повернено із запізненням'
            ELSE NULL
        END AS notes,
        2 AS ord
    FROM alloc_base AS ab
    WHERE ab.alloc_status IN ('returned', 'inspected')

    UNION ALL

    SELECT
        ab.allocation_id,
        1 + ((ab.allocation_id * 3) % 120) AS employee_id,
        'inspection'::text AS event_type,
        GREATEST(ab.start_date + INTERVAL '2 hours', ab.end_date - INTERVAL '30 minutes') AS event_at,
        CASE
            WHEN ab.allocation_id % 19 = 0 THEN 'damaged'
            ELSE 'good'
        END AS condition_status,
        CASE
            WHEN ab.allocation_id % 19 = 0 THEN 'Потребує сервісного огляду або ремонту'
            ELSE NULL
        END AS notes,
        3 AS ord
    FROM alloc_base AS ab
    WHERE ab.alloc_status = 'inspected'
)
INSERT INTO equipment_events
    (event_id, allocation_id, employee_id, event_type, event_at, condition_status, notes)
SELECT
    row_number() OVER (ORDER BY allocation_id, ord) AS event_id,
    allocation_id,
    employee_id,
    event_type,
    event_at,
    condition_status,
    notes
FROM events_expanded;

-- ---------------------------------------------------------------------
-- Синхронізація sequences
-- ---------------------------------------------------------------------
SELECT setval(pg_get_serial_sequence('customers', 'customer_id'),             COALESCE((SELECT MAX(customer_id) FROM customers), 1));
SELECT setval(pg_get_serial_sequence('employees', 'employee_id'),             COALESCE((SELECT MAX(employee_id) FROM employees), 1));
SELECT setval(pg_get_serial_sequence('equipment_types', 'equipment_id'),      COALESCE((SELECT MAX(equipment_id) FROM equipment_types), 1));
SELECT setval(pg_get_serial_sequence('partners', 'partner_id'),               COALESCE((SELECT MAX(partner_id) FROM partners), 1));
SELECT setval(pg_get_serial_sequence('equipment_assets', 'asset_id'),         COALESCE((SELECT MAX(asset_id) FROM equipment_assets), 1));
SELECT setval(pg_get_serial_sequence('reservations', 'reservation_id'),       COALESCE((SELECT MAX(reservation_id) FROM reservations), 1));
SELECT setval(pg_get_serial_sequence('partner_rentals', 'partner_rental_id'), COALESCE((SELECT MAX(partner_rental_id) FROM partner_rentals), 1));
SELECT setval(pg_get_serial_sequence('asset_allocations', 'allocation_id'),   COALESCE((SELECT MAX(allocation_id) FROM asset_allocations), 1));
SELECT setval(pg_get_serial_sequence('equipment_events', 'event_id'),         COALESCE((SELECT MAX(event_id) FROM equipment_events), 1));

COMMIT;

ANALYZE customers;
ANALYZE employees;
ANALYZE equipment_types;
ANALYZE partners;
ANALYZE equipment_assets;
ANALYZE partner_rentals;
ANALYZE reservations;
ANALYZE reservation_items;
ANALYZE asset_allocations;
ANALYZE equipment_events;