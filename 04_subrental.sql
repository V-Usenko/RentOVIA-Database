-- 1. Створення суборенди

BEGIN ISOLATION LEVEL READ COMMITTED;

-- блокуємо рядок пристрою
SELECT asset_id
FROM equipment_assets
WHERE asset_id = 9
FOR UPDATE;

-- створюємо нову оренду
WITH request (rental_id, partner_id, asset_id, start_at, end_at) AS (
    VALUES (
        4, 2, 9,
        TIMESTAMPTZ '2026-12-20 09:00+02',
        TIMESTAMPTZ '2026-12-25 18:00+02'
    )
)
INSERT INTO partner_rentals (
    partner_rental_id, partner_id, asset_id, start_date, end_date, status
)
SELECT rq.rental_id, rq.partner_id, rq.asset_id, rq.start_at, rq.end_at, 'active'
FROM request AS rq
-- перевіряємо чи існують такі партнер і запит
JOIN partners AS p ON p.partner_id = rq.partner_id
JOIN equipment_assets AS ea ON ea.asset_id = rq.asset_id
-- додаємо умови для створення оренди + відсутность перетину дат оренди
WHERE p.is_active = TRUE
  AND ea.ownership_type = 'partner'
  AND rq.start_at < rq.end_at
  AND NOT EXISTS (
      SELECT 1
      FROM partner_rentals AS pr
      WHERE pr.asset_id = rq.asset_id
        AND pr.status = 'active'
        AND pr.returned_at IS NULL
        AND pr.start_date < rq.end_at
        AND pr.end_date > rq.start_at
  )
-- перевіряємо щоб був створений рядок через RETURNING щоб не навантажувати базу даних ще одним SELECT
RETURNING partner_rental_id, partner_id, asset_id, start_date, end_date, status;

COMMIT;


-- 2. Перевірка перед призначенням партнерського обладнання клієнту
SELECT
    ea.asset_id,
    ea.inventory_code,
    ea.ownership_type,
    ea.is_available,
    r.reservation_id,
    r.start_date AS r_start,
    r.end_date AS r_end,
-- перевіряємо чи є партнерська оренда яка покриває весь період нового бронювання для клієнта
    EXISTS (
        SELECT 1
        FROM partner_rentals AS pr
		JOIN partners AS p ON p.partner_id = pr.partner_id
        WHERE pr.asset_id = ea.asset_id
          AND pr.status = 'active'
		  AND p.is_active = TRUE
          AND pr.returned_at IS NULL
          AND pr.start_date <= r.start_date
          AND pr.end_date >= r.end_date
    ) AS covered_by_partner,
-- перевіряємо чи нема бронювання пристрою на період нового бронювання
    NOT EXISTS (
        SELECT 1
        FROM asset_allocations AS aa
        JOIN reservations AS r_ob ON r_ob.reservation_id = aa.reservation_id
        WHERE aa.asset_id = ea.asset_id
          AND aa.status IN ('allocated', 'issued', 'returned')
          AND r_ob.status IN ('confirmed', 'active')
          AND r_ob.start_date < r.end_date
          AND r_ob.end_date > r.start_date
    ) AS no_overlap_in_booking,
-- перевіряє щоб у пристроя не було простроченої видачі
    NOT EXISTS (
        SELECT 1
        FROM asset_allocations AS aa
        JOIN reservations AS r_od ON r_od.reservation_id = aa.reservation_id
        WHERE aa.asset_id = ea.asset_id
          AND aa.status = 'issued'
          AND r_od.end_date <= TIMESTAMPTZ '2026-12-04 08:00+02'
    ) AS no_overdue,
-- перевіряємо щоб пристрій вже пройшов інспекцію
    NOT EXISTS (
        SELECT 1
        FROM asset_allocations AS aa
        WHERE aa.asset_id = ea.asset_id
          AND aa.status = 'returned'
    ) AS no_unready_inspection,
-- загальна перевірка яка об'єднує всі попередні
    (
        ea.is_available = TRUE
		AND ea.ownership_type = 'partner'
		-- є партнерська оренда на потрібний час
        AND EXISTS (
            SELECT 1
            FROM partner_rentals AS pr
			JOIN partners AS p ON p.partner_id = pr.partner_id
            WHERE pr.asset_id = ea.asset_id
              AND pr.status = 'active'
			  AND p.is_active = TRUE
              AND pr.returned_at IS NULL
              AND pr.start_date <= r.start_date
              AND pr.end_date >= r.end_date
        )
		-- нема бронювання пристрою на період нового бронювання
        AND NOT EXISTS (
            SELECT 1
            FROM asset_allocations AS aa
            JOIN reservations AS r_ob ON r_ob.reservation_id = aa.reservation_id
            WHERE aa.asset_id = ea.asset_id
              AND aa.status IN ('allocated', 'issued', 'returned')
              AND r_ob.status IN ('confirmed', 'active')
              AND r_ob.start_date < r.end_date
              AND r_ob.end_date > r.start_date
        )
		-- пристрій повернений попереднім клієнтом
        AND NOT EXISTS (
            SELECT 1
            FROM asset_allocations AS aa
            JOIN reservations AS r_od ON r_od.reservation_id = aa.reservation_id
            WHERE aa.asset_id = ea.asset_id
              AND aa.status = 'issued'
              AND r_od.end_date <= TIMESTAMPTZ '2026-12-04 08:00+02'
        )
		-- пристрій пройшов інспекцію
        AND NOT EXISTS (
            SELECT 1
            FROM asset_allocations AS aa
            WHERE aa.asset_id = ea.asset_id
              AND aa.status = 'returned'
        )
    ) AS allowed_to_assign
FROM equipment_assets AS ea
JOIN reservations AS r ON r.reservation_id = 10
WHERE ea.asset_id = 9;
-- для цього запиту allowed_to_assign буде false адже партнерська оренда не покриває весь час нового бронювання


-- 3. Повернення (приклад з ROLLBACK)
BEGIN;

UPDATE partner_rentals
SET status = 'returned',
    returned_at = TIMESTAMPTZ '2026-12-24 12:00+02'
-- щоб уникнути повторної обробки повернення додаємо умову що статус до цього має бути active
WHERE partner_rental_id = 4
  AND status = 'active'

RETURNING partner_rental_id, asset_id, status, returned_at;

ROLLBACK;

-- Перевірка після ROLLBACK
SELECT partner_rental_id, asset_id, status, returned_at
FROM partner_rentals
WHERE partner_rental_id = 4;
-- запис залишається 'active' і returned_at = NULL


-- 4. Повернення (приклад з COMMIT)
BEGIN;

UPDATE partner_rentals as pr
SET status = 'returned',
    returned_at = TIMESTAMPTZ '2026-12-24 12:00+02'
WHERE partner_rental_id = 4
  AND status = 'active'
  -- забороняємо надати статус returned якщо пристрій зарезервований або виданий клієнту
  AND NOT EXISTS (
      SELECT 1
      FROM asset_allocations AS aa
      JOIN reservations AS r ON r.reservation_id = aa.reservation_id
      WHERE aa.asset_id = pr.asset_id
        AND aa.status IN ('allocated', 'issued', 'returned')
        AND r.status IN ('confirmed', 'active')
  )
RETURNING partner_rental_id, asset_id, status, returned_at;

-- міняємо статус пристою на недоступний
UPDATE equipment_assets AS ea
SET is_available = FALSE
WHERE ea.asset_id = 9
  AND EXISTS (
      SELECT 1
      FROM partner_rentals AS pr
      WHERE pr.partner_rental_id = 4
        AND pr.asset_id = ea.asset_id
        AND pr.status = 'returned');

COMMIT;

-- Перевірка після COMMIT
SELECT partner_rental_id, asset_id, status, returned_at
FROM partner_rentals
WHERE partner_rental_id = 4;
-- запис стає 'returned' і з'являється returned_at