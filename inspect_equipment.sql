BEGIN ISOLATION LEVEL READ COMMITTED;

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
