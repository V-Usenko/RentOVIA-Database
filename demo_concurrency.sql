-- Concurrency demo: two employees confirm reservations for the same hammer drills at the same time.
-- This file adds no new logic. Tabs A and B run confirm_reservation.sql collected here in one place
-- for an easier live demonstration in pgAdmin on the day of the presentation.


-- ===== Tab Observer:
-- create a second reservation 13 (2 hammer drills, overlapping dates)
SET application_name = 'rent_O';

INSERT INTO reservations (reservation_id, customer_id, start_date, end_date, status)
VALUES (13, 5, '2026-12-16 09:00+02', '2026-12-18 18:00+02', 'requested');

INSERT INTO reservation_items (reservation_id, equipment_id, quantity)
VALUES (13, 2, 2);


SELECT pid,
       application_name,
       state,
       wait_event_type,
       pg_blocking_pids(pid) AS blocker_pids
FROM pg_stat_activity
WHERE application_name IN ('rent_A', 'rent_B')
ORDER BY application_name;


SELECT reservation_id,
       status
FROM reservations
WHERE reservation_id IN (12, 13)
ORDER BY reservation_id;

SELECT reservation_id,
       asset_id
FROM asset_allocations
WHERE reservation_id IN (12, 13)
ORDER BY asset_id;


-- ===== Tab Participant A
-- employee A confirms reservation 12
SET application_name = 'rent_A';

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

-- ===== Tab Participant B
-- employee B confirms reservation 13 (waits for A)
SET application_name = 'rent_B';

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
        employee_id = 2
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
