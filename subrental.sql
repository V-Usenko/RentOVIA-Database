-- 1. Перевірка перед створенням суборенди
-- Перевіряємо чи активний партнер і чи немає перетину з іншою активною суборендою [start, end)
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
-- Виведе дані про конкретного партнера (якщо він існує і is_active = TRUE) та дані про конфліктну суборенду якщо вона є

-- Якщо немає конфліктної суборенди то оформлюємо суборенду в транзакції:
BEGIN;
INSERT INTO partner_rentals (partner_id, asset_id, start_date, end_date, status, returned_at)
VALUES (1, 1, TIMESTAMPTZ '2026-12-20 09:00+02', TIMESTAMPTZ '2026-12-25 18:00+02', 'active', NULL);
COMMIT;


-- 2. Перевірка перед призначенням партнерського обладнання клієнту
-- Перевіряємо чи період бронювання клієнта вкладається в активний період суборенди і чи немає іншого активного призначення на цей пристрій у період що перетинається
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
-- Перевіряє чи можна призначити конкрентий пристрій (asset_id = 9) на конкретне бронювання (reservation_id = 10)
-- Перша перевірка - строки активної суборенди в partner_rentals
-- Друга перевірка - відсутність перетинів з іншими бронюваннями клієнтів


-- 3. Оновлення статусу суборенди при поверненні
BEGIN;
UPDATE partner_rentals
SET status = 'returned',
    returned_at = TIMESTAMPTZ '2026-12-12 09:00+02'
WHERE partner_rental_id = 1;
-- ROLLBACK;
COMMIT;