BEGIN ISOLATION LEVEL READ COMMITTED;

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
