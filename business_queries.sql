-- Q1. Equipment availability for a given date range

-- Q2. Current allocated equipment ready to be issued

-- Q3. Queue of unfinished returns(overdue and awaiting inspection)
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
    CASE 
        WHEN ret.event_at IS NULL THEN 'overdue'
        ELSE 'awaiting_inspection'
    END AS action_required,
    GREATEST(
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
WHERE inspection.event_id IS NULL
    AND (ret.event_id IS NOT NULL OR r.end_date < p.as_of)
ORDER BY aa.allocation_id ASC;
-- Q4. The demand for each equipment type over a specified period

WITH params AS (
    SELECT
    TIMESTAMPTZ '2026-11-01 00:00+02:00' AS period_start,
    TIMESTAMPTZ '2026-12-01 00:00+02:00' AS period_end
)
SELECT 	
    et.equipment_id, 
    et.name,
    SUM(ri.quantity) AS requested_units,
    COUNT(*) AS reservation_count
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