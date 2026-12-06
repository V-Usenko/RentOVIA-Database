-- Demo: COMMIT and ROLLBACK.
-- Data: run 02_test_data.sql first. Run one STEP at a time; every pass is true.

-- ===== STEP 1: before: reservation 12
-- Result: requested, no allocations
SELECT reservation_id,
       status,
       status = 'requested' AS pass
FROM reservations
WHERE reservation_id = 12;

SELECT allocation_id,
       asset_id,
       status
FROM asset_allocations
WHERE reservation_id = 12
ORDER BY allocation_id;

-- ===== STEP 2: COMMIT: confirm reservation 12
-- Result: 3 assets allocated and saved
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

-- ===== STEP 3: after COMMIT
-- Result: confirmed, 3 allocations kept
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

-- ===== STEP 4: before: reservation 6
-- Result: confirmed, allocations 7 and 8 allocated, no events
SELECT reservation_id,
       status,
       status = 'confirmed' AS pass
FROM reservations
WHERE reservation_id = 6;

SELECT allocation_id,
       asset_id,
       status
FROM asset_allocations
WHERE reservation_id = 6
ORDER BY allocation_id;

SELECT e.event_id,
       e.allocation_id,
       e.event_type,
       e.condition_status
FROM equipment_events AS e
JOIN asset_allocations AS aa
    ON aa.allocation_id = e.allocation_id
WHERE aa.reservation_id = 6
ORDER BY e.event_id;

-- ===== STEP 5: issue reservation 6, then an error in the same transaction
-- Result: issue done inside the transaction, then ERROR duplicate key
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

-- error: the same issue event again
INSERT INTO equipment_events (event_id, allocation_id, employee_id, event_type, condition_status)
VALUES (100, 7, 2, 'issue', 'good');

-- ===== STEP 6: rollback
-- Result: all changes of the transaction undone
ROLLBACK;

-- ===== STEP 7: after ROLLBACK
-- Result: same as step 4, no partial changes left
SELECT reservation_id,
       status,
       status = 'confirmed' AS pass
FROM reservations
WHERE reservation_id = 6;

SELECT allocation_id,
       asset_id,
       status
FROM asset_allocations
WHERE reservation_id = 6
ORDER BY allocation_id;

SELECT e.event_id,
       e.allocation_id,
       e.event_type,
       e.condition_status
FROM equipment_events AS e
JOIN asset_allocations AS aa
    ON aa.allocation_id = e.allocation_id
WHERE aa.reservation_id = 6
ORDER BY e.event_id;
