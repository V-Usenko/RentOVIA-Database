-- Baseline: EXPLAIN (ANALYZE, BUFFERS) для Q1–Q4 та subrental.sql

-- Q1. Equipment available for a given date range
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    1 AS requested_equipment_id,
    TIMESTAMPTZ '2026-12-04 08:00+02:00' AS as_of,
    TIMESTAMPTZ '2026-12-10 09:00+02:00' AS wanted_start,
    TIMESTAMPTZ '2026-12-13 09:00+02:00' AS wanted_end
)
SELECT 
    ea.asset_id, 
    ea.inventory_code, 
    et.equipment_id,
    et.name AS equipment_name,
    ea.ownership_type
FROM equipment_assets AS ea
JOIN equipment_types AS et ON ea.equipment_id = et.equipment_id
CROSS JOIN params AS p
WHERE ea.equipment_id = p.requested_equipment_id
AND ea.is_available = TRUE
AND p.wanted_start >= p.as_of
AND p.wanted_end > p.wanted_start
AND NOT EXISTS ( -- Checking for statuses not allowing reservation for now
    SELECT 1
    FROM asset_allocations AS aa
    JOIN reservations AS r ON aa.reservation_id = r.reservation_id
    WHERE aa.asset_id = ea.asset_id
    AND aa.status IN ('allocated', 'issued', 'returned')
    AND r.status IN ('confirmed', 'active')
    AND r.start_date < p.wanted_end
    AND r.end_date > p.wanted_start
)
AND NOT EXISTS ( -- Checking for overdue issued items
    SELECT 1
    FROM asset_allocations AS aa
    JOIN reservations AS r ON aa.reservation_id = r.reservation_id
    WHERE aa.asset_id = ea.asset_id
    AND aa.status = 'issued'
    AND r.end_date <= p.as_of
)
AND NOT EXISTS ( -- Checking for returned but awaiting inspection
    SELECT 1
    FROM asset_allocations AS aa
    WHERE aa.asset_id = ea.asset_id
    AND aa.status = 'returned'
)
AND ( ea.ownership_type = 'owned' OR 
    EXISTS ( -- Checking subrentals for availability
    SELECT 1
    FROM partner_rentals AS pr
    WHERE pr.asset_id = ea.asset_id
    AND pr.status = 'active'
    AND pr.returned_at IS NULL
    AND pr.start_date <= p.wanted_start
    AND pr.end_date >= p.wanted_end 
    )
)
ORDER BY ea.ownership_type ASC, ea.asset_id ASC;


-- Q2. Current allocated equipment ready to be issued
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    TIMESTAMPTZ '2026-12-04 08:00+02:00' AS shift_start,
    TIMESTAMPTZ '2026-12-04 20:00+02:00' AS shift_end
)
SELECT 
    r.start_date AS scheduled_pickup_at, 
    r.reservation_id, 
    aa.allocation_id, 
    c.full_name AS customer_name, 
    et.name AS equipment_name, 
    ea.asset_id, 
    ea.inventory_code, 
    CASE -- Deciding the 'readiness_status' of an asset ('ready' or any issue)
        WHEN ea.is_available = FALSE THEN 'technical_block'
        WHEN EXISTS (
            SELECT 1
            FROM asset_allocations AS st
            WHERE asset_id = ea.asset_id
            AND status = 'issued'
        ) THEN 'still_with_customer'        
        WHEN EXISTS (
            SELECT 1
            FROM asset_allocations AS st
            WHERE asset_id = ea.asset_id
            AND status = 'returned'
        ) THEN 'awaiting_inspection'
        WHEN ea.ownership_type='partner' AND  NOT EXISTS (
            SELECT 1
            FROM partner_rentals AS pr
            WHERE pr.asset_id = ea.asset_id
            AND pr.status = 'active'    
            AND pr.returned_at IS NULL
            AND pr.start_date <= r.start_date
            AND pr.end_date >= r.end_date
        ) THEN 'no_partner_coverage'
        ELSE 'ready'
    END AS readiness_status
FROM asset_allocations AS aa
JOIN reservations AS r ON aa.reservation_id = r.reservation_id
JOIN equipment_assets AS ea ON aa.asset_id = ea.asset_id
JOIN equipment_types AS et ON ea.equipment_id = et.equipment_id
JOIN customers AS c ON r.customer_id = c.customer_id
CROSS JOIN params AS p
WHERE aa.status = 'allocated' AND r.status IN ('confirmed', 'active')
AND r.start_date >= p.shift_start AND r.start_date < p.shift_end
ORDER BY r.start_date ASC, r.reservation_id ASC, aa.allocation_id ASC;


-- Q3. Queue of unfinished returns(overdue and awaiting inspection)
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    TIMESTAMPTZ '2026-12-04 08:00+02:00' AS as_of
)
SELECT 
    r.reservation_id, aa.allocation_id, 
    aa.asset_id, ea.inventory_code, 
    c.full_name AS customer_name, 
    r.end_date AS due_at,
    ret.event_at AS returned_at, 
    CASE -- If no return event - then overdue, else inspection
        WHEN ret.event_at IS NULL THEN 'overdue'
        ELSE 'awaiting_inspection'
    END AS action_required,
    GREATEST( -- Calculates delay from end_date to return 
--(or to current time if ret.event_at is NULL), min 0 seconds, no negative values
        INTERVAL '0 seconds',
        COALESCE(ret.event_at, p.as_of) - r.end_date
    ) AS delay
FROM asset_allocations AS aa
JOIN reservations AS r ON aa.reservation_id = r.reservation_id
JOIN equipment_assets AS ea ON aa.asset_id = ea.asset_id
JOIN customers AS c ON r.customer_id = c.customer_id
CROSS JOIN params AS p
JOIN equipment_events AS issued
    ON issued.allocation_id = aa.allocation_id
    AND issued.event_type = 'issue'
    AND issued.event_at <= p.as_of
LEFT JOIN equipment_events AS ret
    ON ret.allocation_id = aa.allocation_id
    AND ret.event_type = 'return'
    AND ret.event_at <= p.as_of
LEFT JOIN equipment_events AS inspection
    ON inspection.allocation_id = aa.allocation_id
    AND inspection.event_type = 'inspection'
    AND inspection.event_at <= p.as_of
WHERE inspection.event_id IS NULL --Shows only not inspected or overdue assets
    AND (ret.event_id IS NOT NULL OR r.end_date < p.as_of)
ORDER BY aa.allocation_id ASC;


-- Q4. The demand for each equipment type over a specified period
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    TIMESTAMPTZ '2026-11-01 00:00+02:00' AS period_start,
    TIMESTAMPTZ '2026-12-01 00:00+02:00' AS period_end
)
SELECT 	
    et.equipment_id, 
    et.name,
    SUM(ri.quantity) AS requested_units,
    COUNT(*) AS reservation_count,
-- EXTRACT(EPOCH FROM ..) is used for calculating the duration
-- of the rental in seconds, and CEIL is used for rounding higher
    SUM(ri.quantity * et.daily_rate
    * CEIL(EXTRACT(EPOCH FROM (r.end_date - r.start_date)) / 86400.0)) 
    AS estimated_requested_value
FROM
    reservation_items AS ri
JOIN  reservations AS r ON ri.reservation_id = r.reservation_id
JOIN  equipment_types AS et ON ri.equipment_id = et.equipment_id
CROSS JOIN params AS p
WHERE
    r.created_at >= p.period_start AND r.created_at < p.period_end
GROUP BY
    et.equipment_id, et.name
ORDER BY
    requested_units DESC, et.equipment_id ASC;


-- subrental.sql_1 Перевірка перед створенням суборенди
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.partner_id, p.name, pr.partner_rental_id, pr.start_date, pr.end_date, pr.status
FROM partners AS p
LEFT JOIN partner_rentals AS pr
    ON pr.partner_id = p.partner_id
   AND pr.asset_id = 1
   AND pr.status = 'active'
   AND pr.start_date < TIMESTAMPTZ '2026-12-25 18:00+02'
   AND pr.end_date > TIMESTAMPTZ '2026-12-20 09:00+02'
WHERE p.partner_id = 1
  AND p.is_active = TRUE;


-- subrental.sql_2 Перевірка перед призначенням партнерського обладнання клієнту
EXPLAIN (ANALYZE, BUFFERS)
SELECT ea.asset_id, ea.inventory_code, ea.ownership_type, ea.is_available,
       r.reservation_id, r.start_date AS res_start, r.end_date AS res_end,
       EXISTS (
           SELECT 1
           FROM partner_rentals AS pr
           WHERE pr.asset_id = ea.asset_id
             AND pr.status = 'active'
             AND pr.start_date <= r.start_date
             AND pr.end_date >= r.end_date
       ) AS covered_by_partner_rental, -- поверне true якщо є потрібна суборенда
       NOT EXISTS (
           SELECT 1
           FROM asset_allocations AS aa
           JOIN reservations AS r2 ON r2.reservation_id = aa.reservation_id
           WHERE aa.asset_id = ea.asset_id
             AND aa.status NOT IN ('released', 'cancelled')
             AND r2.status != 'cancelled'
             AND r2.start_date < r.end_date
             AND r2.end_date > r.start_date
       ) AS no_booking_overlap -- поверне true якщо конфліктів немає
FROM equipment_assets AS ea
JOIN reservations AS r ON r.reservation_id = 10
WHERE ea.asset_id = 9;




-- Створюємо індекси

CREATE INDEX index_q1 ON asset_allocations (asset_id, status, reservation_id)
WHERE status IN ('allocated', 'issued', 'returned');

CREATE INDEX index_q2 ON asset_allocations (asset_id, status)
WHERE status IN ('issued', 'returned');

CREATE INDEX index_q3 ON equipment_events (allocation_id, event_type, event_at);




-- Indexed: EXPLAIN (ANALYZE, BUFFERS) для Q1–Q4

-- Q1. Equipment available for a given date range
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    1 AS requested_equipment_id,
    TIMESTAMPTZ '2026-12-04 08:00+02:00' AS as_of,
    TIMESTAMPTZ '2026-12-10 09:00+02:00' AS wanted_start,
    TIMESTAMPTZ '2026-12-13 09:00+02:00' AS wanted_end
)
SELECT 
    ea.asset_id, 
    ea.inventory_code, 
    et.equipment_id,
    et.name AS equipment_name,
    ea.ownership_type
FROM equipment_assets AS ea
JOIN equipment_types AS et ON ea.equipment_id = et.equipment_id
CROSS JOIN params AS p
WHERE ea.equipment_id = p.requested_equipment_id
AND ea.is_available = TRUE
AND p.wanted_start >= p.as_of
AND p.wanted_end > p.wanted_start
AND NOT EXISTS ( -- Checking for statuses not allowing reservation for now
    SELECT 1
    FROM asset_allocations AS aa
    JOIN reservations AS r ON aa.reservation_id = r.reservation_id
    WHERE aa.asset_id = ea.asset_id
    AND aa.status IN ('allocated', 'issued', 'returned')
    AND r.status IN ('confirmed', 'active')
    AND r.start_date < p.wanted_end
    AND r.end_date > p.wanted_start
)
AND NOT EXISTS ( -- Checking for overdue issued items
    SELECT 1
    FROM asset_allocations AS aa
    JOIN reservations AS r ON aa.reservation_id = r.reservation_id
    WHERE aa.asset_id = ea.asset_id
    AND aa.status = 'issued'
    AND r.end_date <= p.as_of
)
AND NOT EXISTS ( -- Checking for returned but awaiting inspection
    SELECT 1
    FROM asset_allocations AS aa
    WHERE aa.asset_id = ea.asset_id
    AND aa.status = 'returned'
)
AND ( ea.ownership_type = 'owned' OR 
    EXISTS ( -- Checking subrentals for availability
    SELECT 1
    FROM partner_rentals AS pr
    WHERE pr.asset_id = ea.asset_id
    AND pr.status = 'active'
    AND pr.returned_at IS NULL
    AND pr.start_date <= p.wanted_start
    AND pr.end_date >= p.wanted_end 
    )
)
ORDER BY ea.ownership_type ASC, ea.asset_id ASC;


-- Q2. Current allocated equipment ready to be issued
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    TIMESTAMPTZ '2026-12-04 08:00+02:00' AS shift_start,
    TIMESTAMPTZ '2026-12-04 20:00+02:00' AS shift_end
)
SELECT 
    r.start_date AS scheduled_pickup_at, 
    r.reservation_id, 
    aa.allocation_id, 
    c.full_name AS customer_name, 
    et.name AS equipment_name, 
    ea.asset_id, 
    ea.inventory_code, 
    CASE -- Deciding the 'readiness_status' of an asset ('ready' or any issue)
        WHEN ea.is_available = FALSE THEN 'technical_block'
        WHEN EXISTS (
            SELECT 1
            FROM asset_allocations AS st
            WHERE asset_id = ea.asset_id
            AND status = 'issued'
        ) THEN 'still_with_customer'        
        WHEN EXISTS (
            SELECT 1
            FROM asset_allocations AS st
            WHERE asset_id = ea.asset_id
            AND status = 'returned'
        ) THEN 'awaiting_inspection'
        WHEN ea.ownership_type='partner' AND  NOT EXISTS (
            SELECT 1
            FROM partner_rentals AS pr
            WHERE pr.asset_id = ea.asset_id
            AND pr.status = 'active'    
            AND pr.returned_at IS NULL
            AND pr.start_date <= r.start_date
            AND pr.end_date >= r.end_date
        ) THEN 'no_partner_coverage'
        ELSE 'ready'
    END AS readiness_status
FROM asset_allocations AS aa
JOIN reservations AS r ON aa.reservation_id = r.reservation_id
JOIN equipment_assets AS ea ON aa.asset_id = ea.asset_id
JOIN equipment_types AS et ON ea.equipment_id = et.equipment_id
JOIN customers AS c ON r.customer_id = c.customer_id
CROSS JOIN params AS p
WHERE aa.status = 'allocated' AND r.status IN ('confirmed', 'active')
AND r.start_date >= p.shift_start AND r.start_date < p.shift_end
ORDER BY r.start_date ASC, r.reservation_id ASC, aa.allocation_id ASC;


-- Q3. Queue of unfinished returns(overdue and awaiting inspection)
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    TIMESTAMPTZ '2026-12-04 08:00+02:00' AS as_of
)
SELECT 
    r.reservation_id, aa.allocation_id, 
    aa.asset_id, ea.inventory_code, 
    c.full_name AS customer_name, 
    r.end_date AS due_at,
    ret.event_at AS returned_at, 
    CASE -- If no return event - then overdue, else inspection
        WHEN ret.event_at IS NULL THEN 'overdue'
        ELSE 'awaiting_inspection'
    END AS action_required,
    GREATEST( -- Calculates delay from end_date to return 
--(or to current time if ret.event_at is NULL), min 0 seconds, no negative values
        INTERVAL '0 seconds',
        COALESCE(ret.event_at, p.as_of) - r.end_date
    ) AS delay
FROM asset_allocations AS aa
JOIN reservations AS r ON aa.reservation_id = r.reservation_id
JOIN equipment_assets AS ea ON aa.asset_id = ea.asset_id
JOIN customers AS c ON r.customer_id = c.customer_id
CROSS JOIN params AS p
JOIN equipment_events AS issued
    ON issued.allocation_id = aa.allocation_id
    AND issued.event_type = 'issue'
    AND issued.event_at <= p.as_of
LEFT JOIN equipment_events AS ret
    ON ret.allocation_id = aa.allocation_id
    AND ret.event_type = 'return'
    AND ret.event_at <= p.as_of
LEFT JOIN equipment_events AS inspection
    ON inspection.allocation_id = aa.allocation_id
    AND inspection.event_type = 'inspection'
    AND inspection.event_at <= p.as_of
WHERE inspection.event_id IS NULL --Shows only not inspected or overdue assets
    AND (ret.event_id IS NOT NULL OR r.end_date < p.as_of)
ORDER BY aa.allocation_id ASC;


-- Q4. The demand for each equipment type over a specified period
EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT
    TIMESTAMPTZ '2026-11-01 00:00+02:00' AS period_start,
    TIMESTAMPTZ '2026-12-01 00:00+02:00' AS period_end
)
SELECT 	
    et.equipment_id, 
    et.name,
    SUM(ri.quantity) AS requested_units,
    COUNT(*) AS reservation_count,
-- EXTRACT(EPOCH FROM ..) is used for calculating the duration
-- of the rental in seconds, and CEIL is used for rounding higher
    SUM(ri.quantity * et.daily_rate
    * CEIL(EXTRACT(EPOCH FROM (r.end_date - r.start_date)) / 86400.0)) 
    AS estimated_requested_value
FROM
    reservation_items AS ri
JOIN  reservations AS r ON ri.reservation_id = r.reservation_id
JOIN  equipment_types AS et ON ri.equipment_id = et.equipment_id
CROSS JOIN params AS p
WHERE
    r.created_at >= p.period_start AND r.created_at < p.period_end
GROUP BY
    et.equipment_id, et.name
ORDER BY
    requested_units DESC, et.equipment_id ASC;


