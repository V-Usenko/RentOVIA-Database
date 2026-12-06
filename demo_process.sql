-- Demo: full rental process and error cases.
-- Data: run 02_test_data.sql first. Run one STEP at a time; every pass is true.

-- ===== STEP 1: confirm reservation 12 (3 hammer drills)
-- Result: assets 10, 11, 12 allocated, reservation confirmed
BEGIN;

-- 1. Lock the reservation
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 12
FOR UPDATE;

-- 2. Lock assets of the needed types in asset_id order
SELECT a.asset_id
FROM equipment_assets AS a
JOIN reservation_items AS ri
    ON ri.equipment_id = a.equipment_id
WHERE ri.reservation_id = 12
ORDER BY a.asset_id
FOR UPDATE OF a;

-- 3. Find free assets, confirm only if there are enough, allocate them 
WITH free_assets AS (
    SELECT a.asset_id,
           a.equipment_id,
           ROW_NUMBER() OVER (PARTITION BY a.equipment_id ORDER BY a.asset_id) AS rn
    FROM equipment_assets AS a
    JOIN reservation_items AS ri
        ON ri.equipment_id = a.equipment_id
    JOIN reservations AS r
        ON r.reservation_id = ri.reservation_id
    WHERE ri.reservation_id = 12
      AND a.is_available
      -- not busy: booked on overlapping dates, overdue or waiting for inspection
      AND NOT EXISTS (
          SELECT 1
          FROM asset_allocations AS aa
          JOIN reservations AS other
              ON other.reservation_id = aa.reservation_id
          WHERE aa.asset_id = a.asset_id
            AND (aa.status = 'returned'
                 OR (aa.status = 'issued' AND other.end_date <= CURRENT_TIMESTAMP)
                 OR (aa.status IN ('allocated', 'issued')
                     AND other.start_date < r.end_date
                     AND r.start_date < other.end_date))
      )
      -- partner asset only inside an active partner rental
      AND (a.ownership_type = 'owned'
           OR EXISTS (
               SELECT 1
               FROM partner_rentals AS pr
               WHERE pr.asset_id = a.asset_id
                 AND pr.status = 'active'
                 AND pr.start_date <= r.start_date
                 AND pr.end_date >= r.end_date
           ))
),
confirmed AS (
    UPDATE reservations
    SET status = 'confirmed',
        employee_id = 1
    WHERE reservation_id = 12
      AND status = 'requested'
      AND NOT EXISTS (
          SELECT 1
          FROM reservation_items AS ri
          WHERE ri.reservation_id = 12
            AND ri.quantity > (
                SELECT COUNT(*)
                FROM free_assets AS f
                WHERE f.equipment_id = ri.equipment_id
            )
      )
    RETURNING reservation_id,
              employee_id
)
INSERT INTO asset_allocations (allocation_id, reservation_id, asset_id, employee_id, status)
SELECT (SELECT COALESCE(MAX(allocation_id), 0) FROM asset_allocations) + ROW_NUMBER() OVER (ORDER BY f.asset_id),
       c.reservation_id,
       f.asset_id,
       c.employee_id,
       'allocated'
FROM confirmed AS c
JOIN reservation_items AS ri
    ON ri.reservation_id = c.reservation_id
JOIN free_assets AS f
    ON f.equipment_id = ri.equipment_id
WHERE f.rn <= ri.quantity
ORDER BY f.asset_id
RETURNING allocation_id,
          asset_id;

-- 4. Current status
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 12;

COMMIT;

-- Check
SELECT reservation_id,
       status,
       status = 'confirmed' AS pass
FROM reservations
WHERE reservation_id = 12;

SELECT allocation_id,
       asset_id,
       status
FROM asset_allocations
WHERE reservation_id = 12
ORDER BY allocation_id;

-- ===== STEP 2: setup: reservation 13 (2 hammer drills, overlapping dates)
-- Result: reservation 13 created
INSERT INTO reservations (reservation_id, customer_id, start_date, end_date, status)
VALUES (13, 5, '2026-12-16 09:00+02', '2026-12-18 18:00+02', 'requested');

INSERT INTO reservation_items (reservation_id, equipment_id, quantity)
VALUES (13, 2, 2);

-- ===== STEP 3: ERROR CASE 1: confirm 13, only 1 drill left
-- Result: rejected (0 rows), 13 stays requested
BEGIN;

-- 1. Lock the reservation
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 13
FOR UPDATE;

-- 2. Lock assets of the needed types in asset_id order
SELECT a.asset_id
FROM equipment_assets AS a
JOIN reservation_items AS ri
    ON ri.equipment_id = a.equipment_id
WHERE ri.reservation_id = 13
ORDER BY a.asset_id
FOR UPDATE OF a;

-- 3. Find free assets, confirm only if there are enough, allocate them 
WITH free_assets AS (
    SELECT a.asset_id,
           a.equipment_id,
           ROW_NUMBER() OVER (PARTITION BY a.equipment_id ORDER BY a.asset_id) AS rn
    FROM equipment_assets AS a
    JOIN reservation_items AS ri
        ON ri.equipment_id = a.equipment_id
    JOIN reservations AS r
        ON r.reservation_id = ri.reservation_id
    WHERE ri.reservation_id = 13
      AND a.is_available
      -- not busy: booked on overlapping dates, overdue or waiting for inspection
      AND NOT EXISTS (
          SELECT 1
          FROM asset_allocations AS aa
          JOIN reservations AS other
              ON other.reservation_id = aa.reservation_id
          WHERE aa.asset_id = a.asset_id
            AND (aa.status = 'returned'
                 OR (aa.status = 'issued' AND other.end_date <= CURRENT_TIMESTAMP)
                 OR (aa.status IN ('allocated', 'issued')
                     AND other.start_date < r.end_date
                     AND r.start_date < other.end_date))
      )
      -- partner asset only inside an active partner rental
      AND (a.ownership_type = 'owned'
           OR EXISTS (
               SELECT 1
               FROM partner_rentals AS pr
               WHERE pr.asset_id = a.asset_id
                 AND pr.status = 'active'
                 AND pr.start_date <= r.start_date
                 AND pr.end_date >= r.end_date
           ))
),
confirmed AS (
    UPDATE reservations
    SET status = 'confirmed',
        employee_id = 1
    WHERE reservation_id = 13
      AND status = 'requested'
      AND NOT EXISTS (
          SELECT 1
          FROM reservation_items AS ri
          WHERE ri.reservation_id = 13
            AND ri.quantity > (
                SELECT COUNT(*)
                FROM free_assets AS f
                WHERE f.equipment_id = ri.equipment_id
            )
      )
    RETURNING reservation_id,
              employee_id
)
INSERT INTO asset_allocations (allocation_id, reservation_id, asset_id, employee_id, status)
SELECT (SELECT COALESCE(MAX(allocation_id), 0) FROM asset_allocations) + ROW_NUMBER() OVER (ORDER BY f.asset_id),
       c.reservation_id,
       f.asset_id,
       c.employee_id,
       'allocated'
FROM confirmed AS c
JOIN reservation_items AS ri
    ON ri.reservation_id = c.reservation_id
JOIN free_assets AS f
    ON f.equipment_id = ri.equipment_id
WHERE f.rn <= ri.quantity
ORDER BY f.asset_id
RETURNING allocation_id,
          asset_id;

-- 4. Current status
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 13;

COMMIT;

-- Check
SELECT reservation_id,
       status,
       status = 'requested' AS pass
FROM reservations
WHERE reservation_id = 13;

SELECT allocation_id,
       asset_id,
       status
FROM asset_allocations
WHERE reservation_id = 13
ORDER BY allocation_id;

-- ===== STEP 4: ERROR CASE 2: issue 7 (damaged / not returned / not inspected assets)
-- Result: rejected (0 rows), 7 stays confirmed, no events
BEGIN;

-- 1. Lock the reservation
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 7
FOR UPDATE;

-- 2. Lock its assets in asset_id order
SELECT a.asset_id
FROM asset_allocations AS aa
JOIN equipment_assets AS a
    ON a.asset_id = aa.asset_id
WHERE aa.reservation_id = 7
ORDER BY a.asset_id
FOR UPDATE OF a;

-- 3. Issue only if every allocated asset is ready, record events
WITH issued AS (
    UPDATE reservations
    SET status = 'active'
    WHERE reservation_id = 7
      AND status IN ('confirmed', 'active')
      -- no damaged asset and none still with a customer or waiting for inspection
      AND NOT EXISTS (
          SELECT 1
          FROM asset_allocations AS aa
          JOIN equipment_assets AS a
              ON a.asset_id = aa.asset_id
          WHERE aa.reservation_id = 7
            AND aa.status = 'allocated'
            AND (NOT a.is_available
                 OR EXISTS (
                     SELECT 1
                     FROM asset_allocations AS other
                     WHERE other.asset_id = aa.asset_id
                       AND other.status IN ('issued', 'returned')
                 ))
      )
    RETURNING reservation_id
),
handed AS (
    UPDATE asset_allocations AS aa
    SET status = 'issued'
    FROM issued AS i
    WHERE aa.reservation_id = i.reservation_id
      AND aa.status = 'allocated'
    RETURNING aa.allocation_id
)
INSERT INTO equipment_events (event_id, allocation_id, employee_id, event_type, condition_status)
SELECT (SELECT COALESCE(MAX(event_id), 0) FROM equipment_events) + ROW_NUMBER() OVER (ORDER BY allocation_id),
       allocation_id,
       2,
       'issue',
       'good'
FROM handed
RETURNING event_id,
          allocation_id;

-- 4. Current status
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 7;

COMMIT;

-- Check
SELECT reservation_id,
       status,
       status = 'confirmed' AS pass
FROM reservations
WHERE reservation_id = 7;

SELECT e.event_id,
       e.allocation_id,
       e.event_type,
       e.condition_status
FROM equipment_events AS e
JOIN asset_allocations AS aa
    ON aa.allocation_id = e.allocation_id
WHERE aa.reservation_id = 7
ORDER BY e.event_id;

-- ===== STEP 5: issue reservation 6
-- Result: 2 issue events recorded, reservation active
BEGIN;

-- 1. Lock the reservation
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 6
FOR UPDATE;

-- 2. Lock its assets in asset_id order
SELECT a.asset_id
FROM asset_allocations AS aa
JOIN equipment_assets AS a
    ON a.asset_id = aa.asset_id
WHERE aa.reservation_id = 6
ORDER BY a.asset_id
FOR UPDATE OF a;

-- 3. Issue only if every allocated asset is ready, record events
WITH issued AS (
    UPDATE reservations
    SET status = 'active'
    WHERE reservation_id = 6
      AND status IN ('confirmed', 'active')
      -- no damaged asset and none still with a customer or waiting for inspection
      AND NOT EXISTS (
          SELECT 1
          FROM asset_allocations AS aa
          JOIN equipment_assets AS a
              ON a.asset_id = aa.asset_id
          WHERE aa.reservation_id = 6
            AND aa.status = 'allocated'
            AND (NOT a.is_available
                 OR EXISTS (
                     SELECT 1
                     FROM asset_allocations AS other
                     WHERE other.asset_id = aa.asset_id
                       AND other.status IN ('issued', 'returned')
                 ))
      )
    RETURNING reservation_id
),
handed AS (
    UPDATE asset_allocations AS aa
    SET status = 'issued'
    FROM issued AS i
    WHERE aa.reservation_id = i.reservation_id
      AND aa.status = 'allocated'
    RETURNING aa.allocation_id
)
INSERT INTO equipment_events (event_id, allocation_id, employee_id, event_type, condition_status)
SELECT (SELECT COALESCE(MAX(event_id), 0) FROM equipment_events) + ROW_NUMBER() OVER (ORDER BY allocation_id),
       allocation_id,
       2,
       'issue',
       'good'
FROM handed
RETURNING event_id,
          allocation_id;

-- 4. Current status
SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id = 6;

COMMIT;

-- Check
SELECT reservation_id,
       status,
       status = 'active' AS pass
FROM reservations
WHERE reservation_id = 6;

SELECT e.event_id,
       e.allocation_id,
       e.event_type,
       e.condition_status
FROM equipment_events AS e
JOIN asset_allocations AS aa
    ON aa.allocation_id = e.allocation_id
WHERE aa.reservation_id = 6
ORDER BY e.event_id;

-- ===== STEP 6: partial return: allocation 7 only
-- Result: 1 return event recorded, reservation 6 still active
BEGIN;

-- 1. Return and record the event
WITH returned AS (
    UPDATE asset_allocations
    SET status = 'returned'
    WHERE allocation_id = 7
      AND status = 'issued'
    RETURNING allocation_id
)
INSERT INTO equipment_events (event_id, allocation_id, employee_id, event_type)
SELECT (SELECT COALESCE(MAX(event_id), 0) + 1 FROM equipment_events),
       allocation_id,
       2,
       'return'
FROM returned
RETURNING event_id,
          allocation_id;

-- 2. All devices of this reservation 
SELECT allocation_id,
       asset_id,
       status
FROM asset_allocations
WHERE reservation_id = (
    SELECT reservation_id
    FROM asset_allocations
    WHERE allocation_id = 7
)
ORDER BY allocation_id;

COMMIT;

-- Check
SELECT reservation_id,
       status,
       status = 'active' AS pass
FROM reservations
WHERE reservation_id = 6;

-- ===== STEP 7: return overdue asset 6 (allocation 3)
-- Result: 1 return event recorded
BEGIN;

-- 1. Return and record the event
WITH returned AS (
    UPDATE asset_allocations
    SET status = 'returned'
    WHERE allocation_id = 3
      AND status = 'issued'
    RETURNING allocation_id
)
INSERT INTO equipment_events (event_id, allocation_id, employee_id, event_type)
SELECT (SELECT COALESCE(MAX(event_id), 0) + 1 FROM equipment_events),
       allocation_id,
       2,
       'return'
FROM returned
RETURNING event_id,
          allocation_id;

-- 2. All devices of this reservation 
SELECT allocation_id,
       asset_id,
       status
FROM asset_allocations
WHERE reservation_id = (
    SELECT reservation_id
    FROM asset_allocations
    WHERE allocation_id = 3
)
ORDER BY allocation_id;

COMMIT;

-- ===== STEP 8: inspect allocation 3 as damaged
-- Result: asset 6 unavailable, reservation 3 completed
BEGIN;

-- 1. Lock the reservation of this device
SELECT r.reservation_id,
       r.status
FROM reservations AS r
JOIN asset_allocations AS aa
    ON aa.reservation_id = r.reservation_id
WHERE aa.allocation_id = 3
FOR UPDATE OF r;

-- 2. Inspect, block a damaged asset, record the event
WITH input (condition_status, notes) AS (
    VALUES ('damaged', 'cracked case')
),
inspected AS (
    UPDATE asset_allocations
    SET status = 'inspected'
    WHERE allocation_id = 3
      AND status = 'returned'
    RETURNING allocation_id,
              asset_id
),
blocked AS (
    UPDATE equipment_assets AS a
    SET is_available = FALSE
    FROM inspected AS i, input
    WHERE a.asset_id = i.asset_id
      AND input.condition_status = 'damaged'
)
INSERT INTO equipment_events (event_id, allocation_id, employee_id, event_type, condition_status, notes)
SELECT (SELECT COALESCE(MAX(event_id), 0) + 1 FROM equipment_events),
       i.allocation_id,
       3,
       'inspection',
       input.condition_status,
       input.notes
FROM inspected AS i, input
RETURNING event_id,
          allocation_id,
          condition_status;

-- 3. Complete the reservation when every device is inspected
UPDATE reservations AS r
SET status = 'completed'
WHERE r.reservation_id = (
    SELECT reservation_id
    FROM asset_allocations
    WHERE allocation_id = 3
)
  AND r.status = 'active'
  AND NOT EXISTS (
      SELECT 1
      FROM asset_allocations AS aa
      WHERE aa.reservation_id = r.reservation_id
        AND aa.status NOT IN ('inspected', 'released')
  )
RETURNING r.reservation_id,
          r.status;

COMMIT;

-- Check
SELECT asset_id,
       inventory_code,
       is_available,
       is_available = FALSE AS pass
FROM equipment_assets
WHERE asset_id = 6;

SELECT reservation_id,
       status,
       status = 'completed' AS pass
FROM reservations
WHERE reservation_id = 3;

-- ===== STEP 9: DB rule: duplicate return event
-- Result: blocked by the database (ERROR duplicate key)
INSERT INTO equipment_events (event_id, allocation_id, employee_id, event_type)
VALUES (100, 7, 2, 'return');
