BEGIN ISOLATION LEVEL READ COMMITTED;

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
