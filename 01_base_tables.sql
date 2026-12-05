-- 1. Customers
CREATE TABLE customers (
    customer_id integer PRIMARY KEY,
    full_name text NOT NULL,
    email text UNIQUE NOT NULL,
    phone text,
    created_at timestamptz DEFAULT CURRENT_TIMESTAMP
);

-- 2. Employees
CREATE TABLE employees (
    employee_id integer PRIMARY KEY,
    full_name text NOT NULL,
    email text UNIQUE,
    phone text,
    role text NOT NULL,
    is_active boolean NOT NULL DEFAULT TRUE
);

-- 3. Equipment Types
CREATE TABLE equipment_types (
    equipment_id integer PRIMARY KEY,
    name text NOT NULL,
    category text,
    description text,
    daily_rate numeric(10,2) NOT NULL CHECK (daily_rate > 0)
);

-- 4. Equipment Assets
CREATE TABLE equipment_assets (
    asset_id integer PRIMARY KEY,
    equipment_id integer NOT NULL REFERENCES equipment_types(equipment_id),
    serial_number text UNIQUE,
    inventory_code text NOT NULL UNIQUE,
    is_available boolean NOT NULL DEFAULT TRUE,
    ownership_type text NOT NULL CHECK (ownership_type IN ('owned', 'partner'))
);

-- 5. Reservations
CREATE TABLE reservations (
    reservation_id INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL
        REFERENCES customers(customer_id),
    employee_id INTEGER
        REFERENCES employees(employee_id),
    start_date TIMESTAMPTZ NOT NULL,
    end_date TIMESTAMPTZ NOT NULL
        CHECK (end_date > start_date),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status TEXT NOT NULL
        CHECK (status IN ('requested', 'confirmed', 'active', 'cancelled', 'completed')),
    cancelled_by INTEGER NULL
        REFERENCES employees(employee_id)
);

-- 6. Reservation Items
CREATE TABLE reservation_items (
    reservation_id INTEGER NOT NULL
        REFERENCES reservations(reservation_id),
    equipment_id INTEGER NOT NULL
        REFERENCES equipment_types(equipment_id),
    quantity INTEGER NOT NULL
        CHECK (quantity > 0),
    PRIMARY KEY (reservation_id, equipment_id)
);

-- 7. Asset Allocations
CREATE TABLE asset_allocations (
    allocation_id INTEGER PRIMARY KEY,
    reservation_id INTEGER NOT NULL
        REFERENCES reservations(reservation_id),
    asset_id INTEGER NOT NULL
        REFERENCES equipment_assets(asset_id),
    employee_id INTEGER NOT NULL
        REFERENCES employees(employee_id),
    allocated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status TEXT NOT NULL
        CHECK (status IN ('allocated', 'issued', 'returned', 'inspected', 'released'))
);

-- 8. Equipment Events
CREATE TABLE equipment_events (
    event_id integer PRIMARY KEY,
    allocation_id integer NOT NULL REFERENCES asset_allocations(allocation_id),
    employee_id integer NOT NULL REFERENCES employees(employee_id),
    event_type text NOT NULL CHECK (event_type IN ('issue', 'return', 'inspection')),
    event_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    condition_status text CHECK (condition_status IN ('good', 'damaged')),
    notes text,
    UNIQUE (allocation_id, event_type),
    CHECK (event_type = 'return' OR condition_status IS NOT NULL)
);


-- 9. Partners
CREATE TABLE partners (
    partner_id integer PRIMARY KEY,
    name TEXT NOT NULL,
    email TEXT NOT NULL UNIQUE,
    phone TEXT NOT NULL,
    address TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- 10. Partner Rentals
CREATE TABLE partner_rentals (
    partner_rental_id integer PRIMARY KEY,
    partner_id INTEGER NOT NULL
        REFERENCES partners(partner_id),
    asset_id INTEGER NOT NULL
        REFERENCES equipment_assets(asset_id),
    start_date TIMESTAMPTZ NOT NULL,
    end_date TIMESTAMPTZ NOT NULL
        CHECK (end_date > start_date),
    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'returned', 'cancelled')),
    returned_at TIMESTAMPTZ
);
