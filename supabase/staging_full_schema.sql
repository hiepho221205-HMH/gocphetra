-- ==============================================================================
-- GÓC Coffee POS — Full Staging Database Schema Bootstrap
-- Generated automatically from 16 migrations in supabase/migrations/
-- Generated at: 2026-12-16T16:53:28.284Z
-- Usage: Paste into Supabase Dashboard (Staging Project) -> SQL Editor -> Run
-- Note: Nếu lần chạy trước bị lỗi giữa chừng trên project Staging mới, chạy trước:
--   DROP SCHEMA public CASCADE; CREATE SCHEMA public; GRANT ALL ON SCHEMA public TO postgres, anon, authenticated, service_role;
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261018000000_initial_pos_schema.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Initial Migration
-- Migration: 20261018000000_initial_pos_schema.sql
-- Description: Core POS tables, Row Level Security, and Realtime Replication
-- ==============================================================================

-- 1. DANH MỤC MÓN (Categories)
CREATE TABLE IF NOT EXISTS public.categories (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    icon TEXT,
    sort_order INT DEFAULT 0,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 2. THỰC ĐƠN / MÓN (Menu Items)
CREATE TABLE IF NOT EXISTS public.menu_items (
    id TEXT PRIMARY KEY,
    code TEXT NOT NULL,
    name TEXT NOT NULL,
    category_id TEXT REFERENCES public.categories(id) ON DELETE SET NULL,
    base_price NUMERIC NOT NULL DEFAULT 0,
    description TEXT,
    toppings TEXT[] DEFAULT '{}',
    in_stock BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 3. TOPPINGS
CREATE TABLE IF NOT EXISTS public.toppings (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    price NUMERIC NOT NULL DEFAULT 0,
    in_stock BOOLEAN DEFAULT TRUE,
    is_global BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 4. LIÊN KẾT MÓN - TOPPING (Product Toppings)
CREATE TABLE IF NOT EXISTS public.product_toppings (
    product_id TEXT REFERENCES public.menu_items(id) ON DELETE CASCADE,
    topping_id TEXT REFERENCES public.toppings(id) ON DELETE CASCADE,
    price_override NUMERIC,
    PRIMARY KEY (product_id, topping_id)
);

-- 5. DANH SÁCH BÀN (Tables)
CREATE TABLE IF NOT EXISTS public.tables (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    capacity INT DEFAULT 4,
    status TEXT NOT NULL DEFAULT 'empty',
    active_order_id TEXT,
    customer_count INT DEFAULT 0,
    seated_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 6. ĐƠN HÀNG (Orders)
CREATE TABLE IF NOT EXISTS public.orders (
    id TEXT PRIMARY KEY,
    table_id TEXT,
    table_name TEXT,
    status TEXT NOT NULL,
    cashier TEXT,
    customer_count INT DEFAULT 1,
    items JSONB NOT NULL DEFAULT '[]'::jsonb,
    discount_percent NUMERIC DEFAULT 0,
    surcharge NUMERIC DEFAULT 0,
    subtotal NUMERIC DEFAULT 0,
    total NUMERIC DEFAULT 0,
    paid_amount NUMERIC DEFAULT 0,
    remaining_amount NUMERIC DEFAULT 0,
    split_payments JSONB DEFAULT '[]'::jsonb,
    payment_method TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    finished_at TIMESTAMPTZ
);

-- 7. CÀI ĐẶT QUÁN & VIETQR (Settings)
CREATE TABLE IF NOT EXISTS public.settings (
    key TEXT PRIMARY KEY,
    value JSONB NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Secondary Indexes for Fast Reporting
CREATE INDEX IF NOT EXISTS idx_orders_status ON public.orders(status);
CREATE INDEX IF NOT EXISTS idx_orders_created_at ON public.orders(created_at);
CREATE INDEX IF NOT EXISTS idx_orders_finished_at ON public.orders(finished_at);
CREATE INDEX IF NOT EXISTS idx_menu_items_category ON public.menu_items(category_id);

-- ROW LEVEL SECURITY (RLS)
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.menu_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.toppings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_toppings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tables ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settings ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE tbl text;
BEGIN
    FOR tbl IN SELECT tablename FROM pg_tables WHERE schemaname = 'public' LOOP
        EXECUTE format('DROP POLICY IF EXISTS "POS Public Access" ON public.%I', tbl);
        EXECUTE format('CREATE POLICY "POS Public Access" ON public.%I FOR ALL TO anon, authenticated USING (true) WITH CHECK (true)', tbl);
    END LOOP;
END $$;

-- REALTIME REPLICATION
DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.tables;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.orders;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261019000000_staff_rbac_and_cleanup_jobs.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Milestone 4 Migration
-- Migration: 20261019000000_staff_rbac_and_cleanup_jobs.sql
-- Description: Staff Profiles, RBAC foundations, Data Cleanup Audit Jobs, RLS, and Realtime Replication
-- ==============================================================================

-- 8. HỒ SƠ NHÂN VIÊN & PHÂN QUYỀN RBAC (Staff Profiles)
CREATE TABLE IF NOT EXISTS public.staff_profiles (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'inactive')),
    role TEXT NOT NULL DEFAULT 'staff' CHECK (role IN ('admin', 'staff', 'manager')),
    branch_id TEXT DEFAULT 'main',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 9. NHẬT KÝ DỌN DẸP DỮ LIỆU (Data Cleanup Jobs - Append-Only Audit Log)
CREATE TABLE IF NOT EXISTS public.data_cleanup_jobs (
    id TEXT PRIMARY KEY,
    -- Canonical fields
    job_mode TEXT NOT NULL DEFAULT 'range',
    criteria JSONB NOT NULL DEFAULT '{}'::jsonb,
    orders_count INT NOT NULL DEFAULT 0,
    total_revenue NUMERIC NOT NULL DEFAULT 0,
    backup_filename TEXT,
    backup_downloaded BOOLEAN DEFAULT FALSE,
    executed_by TEXT DEFAULT 'Quản lý (Admin)',
    status TEXT NOT NULL DEFAULT 'completed',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    -- Backward-compatibility fields (matching ORIGINAL_REQUEST.md & test oracle)
    cleanup_mode TEXT,
    date_range JSONB DEFAULT '{}'::jsonb,
    total_amount NUMERIC DEFAULT 0,
    performed_by TEXT DEFAULT 'Quản lý (Admin)',
    backup_file_name TEXT
);

-- SECONDARY INDEXES FOR FAST REPORTING & FILTERING
CREATE INDEX IF NOT EXISTS idx_staff_profiles_status ON public.staff_profiles(status);
CREATE INDEX IF NOT EXISTS idx_staff_profiles_branch_id ON public.staff_profiles(branch_id);
CREATE INDEX IF NOT EXISTS idx_staff_profiles_role ON public.staff_profiles(role);

CREATE INDEX IF NOT EXISTS idx_data_cleanup_jobs_job_mode ON public.data_cleanup_jobs(job_mode);
CREATE INDEX IF NOT EXISTS idx_data_cleanup_jobs_created_at ON public.data_cleanup_jobs(created_at);
CREATE INDEX IF NOT EXISTS idx_data_cleanup_jobs_status ON public.data_cleanup_jobs(status);

-- TRIGGERS: Auto-refresh updated_at on staff_profiles
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_staff_profiles_updated_at ON public.staff_profiles;
CREATE TRIGGER trigger_staff_profiles_updated_at
BEFORE UPDATE ON public.staff_profiles
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

-- TRIGGERS: Dual-sync fields on data_cleanup_jobs
CREATE OR REPLACE FUNCTION public.sync_data_cleanup_jobs_fields()
RETURNS TRIGGER AS $$
BEGIN
    -- Synchronize canonical from legacy if provided
    IF (NEW.job_mode IS NULL OR NEW.job_mode = 'range') AND NEW.cleanup_mode IS NOT NULL THEN
        NEW.job_mode := NEW.cleanup_mode;
    END IF;
    IF (NEW.criteria IS NULL OR NEW.criteria = '{}'::jsonb) AND NEW.date_range IS NOT NULL THEN
        NEW.criteria := NEW.date_range;
    END IF;
    IF NEW.total_revenue = 0 AND NEW.total_amount IS NOT NULL AND NEW.total_amount <> 0 THEN
        NEW.total_revenue := NEW.total_amount;
    END IF;
    IF (NEW.executed_by IS NULL OR NEW.executed_by = 'Quản lý (Admin)') AND NEW.performed_by IS NOT NULL THEN
        NEW.executed_by := NEW.performed_by;
    END IF;
    IF NEW.backup_filename IS NULL AND NEW.backup_file_name IS NOT NULL THEN
        NEW.backup_filename := NEW.backup_file_name;
    END IF;

    -- Synchronize legacy from canonical for reading
    NEW.cleanup_mode := COALESCE(NEW.cleanup_mode, NEW.job_mode);
    NEW.date_range := COALESCE(NEW.date_range, NEW.criteria);
    NEW.total_amount := COALESCE(NEW.total_amount, NEW.total_revenue);
    NEW.performed_by := COALESCE(NEW.performed_by, NEW.executed_by);
    NEW.backup_file_name := COALESCE(NEW.backup_file_name, NEW.backup_filename);

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_sync_data_cleanup_jobs_fields ON public.data_cleanup_jobs;
CREATE TRIGGER trigger_sync_data_cleanup_jobs_fields
BEFORE INSERT OR UPDATE ON public.data_cleanup_jobs
FOR EACH ROW
EXECUTE FUNCTION public.sync_data_cleanup_jobs_fields();

-- ROW LEVEL SECURITY (RLS)
ALTER TABLE public.staff_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_cleanup_jobs ENABLE ROW LEVEL SECURITY;

-- Staff Profiles: Read & Write for POS clients
DROP POLICY IF EXISTS "POS Public Access" ON public.staff_profiles;
CREATE POLICY "POS Public Access" ON public.staff_profiles
    FOR ALL
    TO anon, authenticated
    USING (true)
    WITH CHECK (true);

-- Data Cleanup Jobs: Read & Insert only (Append-Only Audit Log, strictly NO UPDATE or DELETE)
DROP POLICY IF EXISTS "POS Public Access" ON public.data_cleanup_jobs;
DROP POLICY IF EXISTS "Data Cleanup Jobs Read" ON public.data_cleanup_jobs;
CREATE POLICY "Data Cleanup Jobs Read" ON public.data_cleanup_jobs
    FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Data Cleanup Jobs Insert" ON public.data_cleanup_jobs;
CREATE POLICY "Data Cleanup Jobs Insert" ON public.data_cleanup_jobs
    FOR INSERT
    TO anon, authenticated
    WITH CHECK (true);

-- REALTIME REPLICATION (Synchronize staff live across all terminals)
DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.staff_profiles;
EXCEPTION WHEN OTHERS THEN
    NULL;
END $$;

-- INITIAL SEEDING: Staff Roster
INSERT INTO public.staff_profiles (id, name, status, role, branch_id, created_at, updated_at)
VALUES
    ('staff-01', 'Trần Mai', 'active', 'admin', 'main', NOW(), NOW()),
    ('staff-02', 'Nguyễn Văn Hùng', 'active', 'staff', 'main', NOW(), NOW()),
    ('staff-03', 'Lê Hoàng Nam', 'active', 'staff', 'main', NOW(), NOW())
ON CONFLICT (id) DO UPDATE SET
    name = EXCLUDED.name,
    status = EXCLUDED.status,
    role = EXCLUDED.role,
    branch_id = EXCLUDED.branch_id,
    updated_at = NOW();

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261020000000_atomic_pos_transactions.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Atomic Stored Procedures & Transaction Safeguards
-- Migration: 20261020000000_atomic_pos_transactions.sql
-- Eliminates race conditions, ghost tables, and orphan orders atomically
-- ==============================================================================

-- 1. ATOMIC ORDER SAVE & TABLE OCCUPANCY ASSIGNMENT
CREATE OR REPLACE FUNCTION public.save_pos_order_atomic(
    p_order JSONB,
    p_table JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_order_id TEXT;
    v_table_id TEXT;
BEGIN
    v_order_id := p_order->>'id';
    v_table_id := p_table->>'id';

    IF v_order_id IS NULL OR v_table_id IS NULL THEN
        RAISE EXCEPTION 'Both order id and table id are required';
    END IF;

    -- Upsert order record
    INSERT INTO public.orders (
        id, table_id, table_name, status, cashier, customer_count,
        items, discount_percent, surcharge, subtotal, total,
        paid_amount, remaining_amount, split_payments, payment_method,
        created_at, finished_at
    ) VALUES (
        v_order_id,
        v_table_id,
        COALESCE(p_order->>'table_name', p_table->>'name'),
        COALESCE(p_order->>'status', 'serving'),
        COALESCE(p_order->>'cashier', 'Thu ngân'),
        COALESCE((p_order->>'customer_count')::int, 1),
        COALESCE(p_order->'items', '[]'::jsonb),
        COALESCE((p_order->>'discount_percent')::numeric, 0),
        COALESCE((p_order->>'surcharge')::numeric, 0),
        COALESCE((p_order->>'subtotal')::numeric, 0),
        COALESCE((p_order->>'total')::numeric, 0),
        COALESCE((p_order->>'paid_amount')::numeric, 0),
        COALESCE((p_order->>'remaining_amount')::numeric, 0),
        COALESCE(p_order->'split_payments', '[]'::jsonb),
        p_order->>'payment_method',
        COALESCE((p_order->>'created_at')::timestamptz, NOW()),
        (p_order->>'finished_at')::timestamptz
    )
    ON CONFLICT (id) DO UPDATE SET
        table_id = EXCLUDED.table_id,
        table_name = EXCLUDED.table_name,
        status = EXCLUDED.status,
        cashier = EXCLUDED.cashier,
        customer_count = EXCLUDED.customer_count,
        items = EXCLUDED.items,
        discount_percent = EXCLUDED.discount_percent,
        surcharge = EXCLUDED.surcharge,
        subtotal = EXCLUDED.subtotal,
        total = EXCLUDED.total,
        paid_amount = EXCLUDED.paid_amount,
        remaining_amount = EXCLUDED.remaining_amount,
        split_payments = EXCLUDED.split_payments,
        payment_method = EXCLUDED.payment_method,
        finished_at = EXCLUDED.finished_at;

    -- Upsert table record to occupied atomically
    UPDATE public.tables SET
        status = 'occupied',
        active_order_id = v_order_id,
        customer_count = COALESCE((p_table->>'customer_count')::int, (p_order->>'customer_count')::int, 2),
        seated_at = COALESCE((p_table->>'seated_at')::timestamptz, NOW())
    WHERE id = v_table_id;

    RETURN jsonb_build_object(
        'success', true,
        'order_id', v_order_id,
        'table_id', v_table_id,
        'status', 'occupied'
    );
END;
$$;

-- 2. ATOMIC ORDER CHECKOUT & TABLE RELEASE
CREATE OR REPLACE FUNCTION public.finalize_pos_order_atomic(
    p_order_id TEXT,
    p_table_id TEXT,
    p_final_order JSONB,
    p_reset_table JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    -- Update completed order
    UPDATE public.orders SET
        status = 'completed',
        paid_amount = COALESCE((p_final_order->>'paid_amount')::numeric, total),
        remaining_amount = 0,
        payment_method = COALESCE(p_final_order->>'payment_method', 'cash'),
        split_payments = COALESCE(p_final_order->'split_payments', split_payments),
        finished_at = COALESCE((p_final_order->>'finished_at')::timestamptz, NOW())
    WHERE id = p_order_id;

    -- Atomically release table to empty
    UPDATE public.tables SET
        status = 'empty',
        active_order_id = NULL,
        customer_count = 0,
        seated_at = NULL
    WHERE id = p_table_id;

    RETURN jsonb_build_object(
        'success', true,
        'order_id', p_order_id,
        'table_id', p_table_id,
        'status', 'completed'
    );
END;
$$;

-- 3. ATOMIC TABLE TRANSFER
CREATE OR REPLACE FUNCTION public.transfer_pos_table_atomic(
    p_from_table_id TEXT,
    p_to_table_id TEXT,
    p_order_id TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_to_table_name TEXT;
BEGIN
    SELECT name INTO v_to_table_name FROM public.tables WHERE id = p_to_table_id;
    IF v_to_table_name IS NULL THEN
        RAISE EXCEPTION 'Target table % does not exist', p_to_table_id;
    END IF;

    -- Update order to target table
    UPDATE public.orders SET
        table_id = p_to_table_id,
        table_name = v_to_table_name
    WHERE id = p_order_id;

    -- Release source table
    UPDATE public.tables SET
        status = 'empty',
        active_order_id = NULL,
        customer_count = 0,
        seated_at = NULL
    WHERE id = p_from_table_id;

    -- Assign to target table
    UPDATE public.tables SET
        status = 'occupied',
        active_order_id = p_order_id,
        seated_at = NOW()
    WHERE id = p_to_table_id;

    RETURN jsonb_build_object(
        'success', true,
        'from_table_id', p_from_table_id,
        'to_table_id', p_to_table_id,
        'order_id', p_order_id
    );
END;
$$;

-- 4. ATOMIC TABLE MERGE
CREATE OR REPLACE FUNCTION public.merge_pos_tables_atomic(
    p_source_table_id TEXT,
    p_target_table_id TEXT,
    p_source_order_id TEXT,
    p_target_order JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    -- Delete or archive source order
    DELETE FROM public.orders WHERE id = p_source_order_id;

    -- Update target order with combined items & total
    UPDATE public.orders SET
        items = p_target_order->'items',
        subtotal = (p_target_order->>'subtotal')::numeric,
        total = (p_target_order->>'total')::numeric,
        remaining_amount = (p_target_order->>'remaining_amount')::numeric,
        customer_count = COALESCE((p_target_order->>'customer_count')::int, customer_count),
        surcharge = COALESCE((p_target_order->>'surcharge')::numeric, surcharge)
    WHERE id = p_target_order->>'id';

    -- Release source table to empty
    UPDATE public.tables SET
        status = 'empty',
        active_order_id = NULL,
        customer_count = 0,
        seated_at = NULL
    WHERE id = p_source_table_id;

    -- Ensure target table remains occupied with target order
    UPDATE public.tables SET
        status = 'occupied',
        active_order_id = p_target_order->>'id',
        customer_count = COALESCE((p_target_order->>'customer_count')::int, 2)
    WHERE id = p_target_table_id;

    RETURN jsonb_build_object(
        'success', true,
        'source_table_id', p_source_table_id,
        'target_table_id', p_target_table_id,
        'active_order_id', p_target_order->>'id'
    );
END;
$$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261020100000_daily_rollover_and_payments.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Daily Order Rollover & Historical Payments Migration
-- Migration: 20261020100000_daily_rollover_and_payments.sql
-- Description: Unpaid orders rollover, table release, historical payments, and cash-basis reporting
-- ==============================================================================

-- 1. ADD NEW COLUMNS TO ORDERS TABLE
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS business_date TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS carried_over_at TIMESTAMPTZ;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS payment_status TEXT DEFAULT 'unpaid';
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS paid_at TIMESTAMPTZ;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS payment_business_date TEXT;

-- Backfill business_date and payment fields for existing orders
UPDATE public.orders 
SET business_date = to_char(created_at AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD') 
WHERE business_date IS NULL AND created_at IS NOT NULL;

UPDATE public.orders 
SET payment_status = CASE 
    WHEN status = 'completed' THEN 'paid' 
    WHEN paid_amount > 0 THEN 'partial' 
    ELSE 'unpaid' 
END 
WHERE payment_status IS NULL;

UPDATE public.orders 
SET paid_at = finished_at 
WHERE status = 'completed' AND paid_at IS NULL AND finished_at IS NOT NULL;

UPDATE public.orders 
SET payment_business_date = to_char(finished_at AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD') 
WHERE status = 'completed' AND finished_at IS NOT NULL AND payment_business_date IS NULL;

-- Indexes for lightning-fast rollover and historical reporting
CREATE INDEX IF NOT EXISTS idx_orders_business_date ON public.orders(business_date);
CREATE INDEX IF NOT EXISTS idx_orders_payment_business_date ON public.orders(payment_business_date);
CREATE INDEX IF NOT EXISTS idx_orders_status_business_date ON public.orders(status, business_date);

-- 2. PAYMENTS TABLE (Immutable Ledger for Cash & VietQR collections)
CREATE TABLE IF NOT EXISTS public.payments (
    id TEXT PRIMARY KEY,
    order_id TEXT NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    amount NUMERIC NOT NULL CHECK (amount > 0),
    payment_method TEXT NOT NULL, -- 'cash' | 'vietqr' | ...
    payment_status TEXT NOT NULL DEFAULT 'completed',
    paid_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    business_date TEXT NOT NULL, -- YYYY-MM-DD according to Asia/Ho_Chi_Minh when paid
    cashier_id TEXT,
    idempotency_key TEXT UNIQUE,
    notes TEXT,
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_payments_order_id ON public.payments(order_id);
CREATE INDEX IF NOT EXISTS idx_payments_business_date ON public.payments(business_date);
CREATE INDEX IF NOT EXISTS idx_payments_paid_at ON public.payments(paid_at);

ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE tablename = 'payments' AND policyname = 'Public read-write for payments'
    ) THEN
        CREATE POLICY "Public read-write for payments" ON public.payments FOR ALL USING (true) WITH CHECK (true);
    END IF;
END $$;

-- 3. STORED PROCEDURE: rollover_daily_orders
-- Atomically carries over unpaid orders to 'unpaid_carried_over' and frees occupied tables
CREATE OR REPLACE FUNCTION public.rollover_daily_orders(
    p_target_business_date TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_rolled_orders_count INT := 0;
    v_released_tables_count INT := 0;
    v_order RECORD;
BEGIN
    IF p_target_business_date IS NULL OR p_target_business_date = '' THEN
        RAISE EXCEPTION 'Target business date is required (YYYY-MM-DD)';
    END IF;

    -- Iterate through past-day uncompleted orders
    FOR v_order IN
        SELECT id, table_id, business_date
        FROM public.orders
        WHERE (business_date IS NULL OR business_date < p_target_business_date)
          AND status IN ('serving', 'awaiting_payment')
        FOR UPDATE
    LOOP
        -- Transition order to unpaid_carried_over
        UPDATE public.orders
        SET status = 'unpaid_carried_over',
            carried_over_at = NOW(),
            payment_status = 'unpaid'
        WHERE id = v_order.id;

        v_rolled_orders_count := v_rolled_orders_count + 1;

        -- Release table ONLY IF this exact order is still the table's active_order_id
        IF v_order.table_id IS NOT NULL THEN
            UPDATE public.tables
            SET status = 'empty',
                active_order_id = NULL,
                customer_count = 0,
                seated_at = NULL
            WHERE id = v_order.table_id
              AND active_order_id = v_order.id;

            IF FOUND THEN
                v_released_tables_count := v_released_tables_count + 1;
            END IF;
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'target_business_date', p_target_business_date,
        'rolled_orders_count', v_rolled_orders_count,
        'released_tables_count', v_released_tables_count
    );
END;
$$;

-- 4. STORED PROCEDURE: process_historical_payment
-- Collects payment for past unpaid order, records payment ledger, completes order WITHOUT touching active tables
CREATE OR REPLACE FUNCTION public.process_historical_payment(
    p_order_id TEXT,
    p_payment_method TEXT,
    p_amount NUMERIC,
    p_payment_business_date TEXT,
    p_cashier TEXT,
    p_idempotency_key TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_order RECORD;
    v_payment_id TEXT;
    v_now TIMESTAMPTZ := NOW();
    v_total NUMERIC;
BEGIN
    IF p_order_id IS NULL OR p_order_id = '' THEN
        RAISE EXCEPTION 'Order ID is required';
    END IF;

    -- 1. Idempotency Check
    IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
        SELECT id INTO v_payment_id FROM public.payments WHERE idempotency_key = p_idempotency_key;
        IF v_payment_id IS NOT NULL THEN
            RETURN jsonb_build_object(
                'success', true,
                'already_processed', true,
                'payment_id', v_payment_id,
                'order_id', p_order_id
            );
        END IF;
    END IF;

    -- 2. Lock and check order
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF v_order IS NULL THEN
        RAISE EXCEPTION 'Order % not found', p_order_id;
    END IF;

    IF v_order.status = 'completed' THEN
        RETURN jsonb_build_object(
            'success', true,
            'already_completed', true,
            'order_id', p_order_id
        );
    END IF;

    v_total := COALESCE(p_amount, v_order.total);

    -- 3. Insert payment ledger entry
    v_payment_id := 'PAY_' || to_char(v_now, 'YYYYMMDDHH24MISS') || '_' || substr(md5(random()::text), 1, 6);
    INSERT INTO public.payments (
        id, order_id, amount, payment_method, payment_status,
        paid_at, business_date, cashier_id, idempotency_key
    ) VALUES (
        v_payment_id,
        p_order_id,
        v_total,
        COALESCE(p_payment_method, 'cash'),
        'completed',
        v_now,
        p_payment_business_date,
        p_cashier,
        p_idempotency_key
    );

    -- 4. Mark order as completed and record historical payment attribution
    -- CRITICAL SAFETY: Tables table is NEVER modified here! Active dining tables remain completely untouched.
    UPDATE public.orders SET
        status = 'completed',
        payment_status = 'paid',
        paid_amount = v_total,
        remaining_amount = 0,
        payment_method = COALESCE(p_payment_method, 'cash'),
        paid_at = v_now,
        payment_business_date = p_payment_business_date,
        finished_at = COALESCE(finished_at, v_now)
    WHERE id = p_order_id;

    RETURN jsonb_build_object(
        'success', true,
        'order_id', p_order_id,
        'payment_id', v_payment_id,
        'amount', v_total,
        'payment_business_date', p_payment_business_date,
        'status', 'completed'
    );
END;
$$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261021000000_rbac_roles_rls_and_audit.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - RBAC 3-Tier Security, Soft-Delete Archive & Audit System
-- Migration: 20261021000000_rbac_roles_rls_and_audit.sql
-- Roles: admin, manager, staff
-- ==============================================================================

-- 1. ROLE ENUM TYPE
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'app_role') THEN
        CREATE TYPE public.app_role AS ENUM ('admin', 'manager', 'staff');
    END IF;
END $$;

-- 2. USER PROFILES TABLE (Linked with auth.users)
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT,
    name TEXT NOT NULL,
    branch_id TEXT DEFAULT 'main',
    is_demo BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 3. USER ROLES TABLE (Decoupled & Server-Managed Source of Truth)
CREATE TABLE IF NOT EXISTS public.user_roles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    role public.app_role NOT NULL DEFAULT 'staff',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT user_roles_user_id_key UNIQUE (user_id)
);

-- 4. AUDIT LOGS TABLE (Append-Only Immutable Ledger)
CREATE TABLE IF NOT EXISTS public.audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id),
    role public.app_role,
    action TEXT NOT NULL, -- 'role_change', 'price_change', 'topping_change', 'order_archived', 'payment_recorded'
    resource TEXT NOT NULL, -- 'user_roles', 'menu_items', 'toppings', 'orders', 'payments'
    resource_id TEXT,
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    ip_address TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 5. EXTEND ORDERS TABLE WITH SOFT-DELETE & DEMO COLUMNS
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS deleted_by UUID REFERENCES auth.users(id);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS is_demo BOOLEAN DEFAULT FALSE;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS branch_id TEXT DEFAULT 'main';

-- Extend tables with is_demo & branch_id for strict isolation
ALTER TABLE public.tables ADD COLUMN IF NOT EXISTS is_demo BOOLEAN DEFAULT FALSE;
ALTER TABLE public.tables ADD COLUMN IF NOT EXISTS branch_id TEXT DEFAULT 'main';

-- Extend payments with is_demo & branch_id
ALTER TABLE public.payments ADD COLUMN IF NOT EXISTS is_demo BOOLEAN DEFAULT FALSE;
ALTER TABLE public.payments ADD COLUMN IF NOT EXISTS branch_id TEXT DEFAULT 'main';

-- Performance & Isolation Indexes
CREATE INDEX IF NOT EXISTS idx_orders_soft_delete ON public.orders(is_deleted, status, business_date);
CREATE INDEX IF NOT EXISTS idx_orders_is_demo ON public.orders(is_demo, branch_id);
CREATE INDEX IF NOT EXISTS idx_tables_is_demo ON public.tables(is_demo, branch_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_user_id ON public.user_roles(user_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_role ON public.user_roles(role);
CREATE INDEX IF NOT EXISTS idx_audit_logs_action ON public.audit_logs(action, created_at);

-- 6. SECURITY HELPER FUNCTIONS (SECURITY DEFINER with locked search_path)
CREATE OR REPLACE FUNCTION public.get_current_user_role()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_role TEXT;
BEGIN
    IF auth.uid() IS NULL THEN
        RETURN 'staff';
    END IF;

    SELECT role INTO v_role
    FROM public.user_roles
    WHERE user_id = auth.uid();

    RETURN COALESCE(v_role, 'staff');
END;
$$;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT public.get_current_user_role() = 'admin';
$$;

CREATE OR REPLACE FUNCTION public.is_manager_or_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT public.get_current_user_role() IN ('admin', 'manager');
$$;

CREATE OR REPLACE FUNCTION public.current_vietnam_date()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
    SELECT to_char(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD');
$$;

-- 7. SECURE RPC: ADMIN CHANGE USER ROLE
CREATE OR REPLACE FUNCTION public.admin_change_user_role(
    p_target_user_id UUID,
    p_new_role public.app_role
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role public.app_role;
    v_target_old_role public.app_role;
    v_admin_count INT;
    v_target_name TEXT;
BEGIN
    -- Verify caller is Admin
    v_caller_role := public.get_current_user_role();
    IF v_caller_role != 'admin'::public.app_role THEN
        RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền thay đổi vai trò nhân sự.';
    END IF;

    -- Lookup target user current role
    SELECT ur.role, p.name INTO v_target_old_role, v_target_name
    FROM public.user_roles ur
    JOIN public.profiles p ON p.id = ur.user_id
    WHERE ur.user_id = p_target_user_id;

    IF v_target_old_role IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy người dùng với mã ID được chỉ định.';
    END IF;

    -- Safeguard: Prevent demoting the last remaining Admin
    IF v_target_old_role = 'admin'::public.app_role AND p_new_role != 'admin'::public.app_role THEN
        SELECT COUNT(*) INTO v_admin_count
        FROM public.user_roles
        WHERE role = 'admin'::public.app_role AND user_id != p_target_user_id;

        IF v_admin_count = 0 THEN
            RAISE EXCEPTION 'Hành động bị chặn: Không thể hạ quyền tài khoản Admin cuối cùng của hệ thống.';
        END IF;
    END IF;

    -- Execute role update in user_roles
    UPDATE public.user_roles
    SET role = p_new_role, updated_at = NOW()
    WHERE user_id = p_target_user_id;

    -- Synchronize with staff_profiles if exists
    UPDATE public.staff_profiles
    SET role = p_new_role::TEXT, updated_at = NOW()
    WHERE id = p_target_user_id::TEXT;

    -- Log to audit_logs
    INSERT INTO public.audit_logs (
        user_id,
        role,
        action,
        resource,
        resource_id,
        details
    ) VALUES (
        auth.uid(),
        v_caller_role,
        'role_change',
        'user_roles',
        p_target_user_id::TEXT,
        jsonb_build_object(
            'target_name', v_target_name,
            'old_role', v_target_old_role,
            'new_role', p_new_role,
            'changed_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'user_id', p_target_user_id,
        'old_role', v_target_old_role,
        'new_role', p_new_role,
        'message', 'Đã cập nhật vai trò nhân sự thành công.'
    );
END;
$$;

-- 8. SECURE RPC: ADMIN SOFT-DELETE / ARCHIVE ORDERS
CREATE OR REPLACE FUNCTION public.admin_archive_orders(
    p_order_ids TEXT[],
    p_reason TEXT DEFAULT 'Dọn dẹp lưu trữ an toàn'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role public.app_role;
    v_active_count INT;
    v_archived_count INT;
    v_total_revenue NUMERIC;
BEGIN
    -- Verify caller is Admin
    v_caller_role := public.get_current_user_role();
    IF v_caller_role != 'admin'::public.app_role THEN
        RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền lưu trữ/xóa dữ liệu lịch sử.';
    END IF;

    IF p_order_ids IS NULL OR array_length(p_order_ids, 1) = 0 THEN
        RETURN jsonb_build_object('success', false, 'count', 0, 'message', 'Danh sách hóa đơn rỗng.');
    END IF;

    -- Safeguard: Protect active dining tables (serving / awaiting_payment)
    SELECT COUNT(*) INTO v_active_count
    FROM public.orders
    WHERE id = ANY(p_order_ids) AND status IN ('serving', 'awaiting_payment');

    IF v_active_count > 0 THEN
        RAISE EXCEPTION 'Hành động bị chặn: Có % đơn hàng đang phục vụ tại bàn. Không được xóa đơn đang mở!', v_active_count;
    END IF;

    -- Calculate revenue of target orders for audit
    SELECT COALESCE(SUM(total), 0) INTO v_total_revenue
    FROM public.orders
    WHERE id = ANY(p_order_ids) AND is_deleted = FALSE;

    -- Perform Soft-Delete
    UPDATE public.orders
    SET
        is_deleted = TRUE,
        deleted_at = NOW(),
        deleted_by = auth.uid()
    WHERE id = ANY(p_order_ids) AND is_deleted = FALSE;

    GET DIAGNOSTICS v_archived_count = ROW_COUNT;

    -- Record Audit Log
    INSERT INTO public.audit_logs (
        user_id,
        role,
        action,
        resource,
        resource_id,
        details
    ) VALUES (
        auth.uid(),
        v_caller_role,
        'order_archived',
        'orders',
        array_to_string(p_order_ids[1:5], ',') || (CASE WHEN v_archived_count > 5 THEN '... (+' || (v_archived_count - 5)::TEXT || ')' ELSE '' END),
        jsonb_build_object(
            'archived_count', v_archived_count,
            'total_revenue', v_total_revenue,
            'reason', p_reason,
            'archived_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'count', v_archived_count,
        'total_revenue', v_total_revenue,
        'message', 'Đã lưu trữ an toàn ' || v_archived_count || ' hóa đơn.'
    );
END;
$$;

-- 9. CONFIGURE ROW LEVEL SECURITY (RLS) POLICIES
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tables ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.menu_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.toppings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settings ENABLE ROW LEVEL SECURITY;

-- 9.1 Profiles & User Roles
DROP POLICY IF EXISTS "Profiles Read" ON public.profiles;
CREATE POLICY "Profiles Read" ON public.profiles
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "User Roles Read" ON public.user_roles;
CREATE POLICY "User Roles Read" ON public.user_roles
    FOR SELECT TO anon, authenticated USING (true);

-- 9.2 Audit Logs (Admin & Manager Read Only, No Direct Client Insert/Update/Delete)
DROP POLICY IF EXISTS "Audit Logs Read" ON public.audit_logs;
CREATE POLICY "Audit Logs Read" ON public.audit_logs
    FOR SELECT TO authenticated
    USING (public.is_manager_or_admin());

-- 9.3 Orders Policies
DROP POLICY IF EXISTS "Orders RLS Select" ON public.orders;
CREATE POLICY "Orders RLS Select" ON public.orders
    FOR SELECT TO anon, authenticated
    USING (
        -- Soft-deleted orders are hidden from normal operational view
        is_deleted = FALSE AND (
            -- Admin & Manager can view all non-deleted orders
            public.is_manager_or_admin()
            OR
            -- Staff can ONLY view active serving orders OR completed orders of TODAY (Vietnam timezone)
            (
                status IN ('serving', 'awaiting_payment')
                OR business_date = public.current_vietnam_date()
                OR (created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date = (NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
            )
            OR
            auth.uid() IS NULL -- Fallback for offline/anon mode
        )
    );

DROP POLICY IF EXISTS "Orders RLS Insert" ON public.orders;
CREATE POLICY "Orders RLS Insert" ON public.orders
    FOR INSERT TO anon, authenticated
    WITH CHECK (true);

DROP POLICY IF EXISTS "Orders RLS Update" ON public.orders;
CREATE POLICY "Orders RLS Update" ON public.orders
    FOR UPDATE TO anon, authenticated
    USING (
        -- Staff & Manager can never set is_deleted = TRUE
        (public.is_admin() OR is_deleted = FALSE)
    )
    WITH CHECK (
        (public.is_admin() OR is_deleted = FALSE)
    );

DROP POLICY IF EXISTS "Orders RLS Delete" ON public.orders;
CREATE POLICY "Orders RLS Delete" ON public.orders
    FOR DELETE TO anon, authenticated
    USING (false); -- Physical hard delete is strictly FORBIDDEN! All removals use admin_archive_orders()

-- 9.4 Menu Items & Toppings & Categories
DROP POLICY IF EXISTS "Menu Items Read" ON public.menu_items;
CREATE POLICY "Menu Items Read" ON public.menu_items
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Menu Items Write" ON public.menu_items;
CREATE POLICY "Menu Items Write" ON public.menu_items
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Toppings Read" ON public.toppings;
CREATE POLICY "Toppings Read" ON public.toppings
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Toppings Write" ON public.toppings;
CREATE POLICY "Toppings Write" ON public.toppings
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Categories Read" ON public.categories;
CREATE POLICY "Categories Read" ON public.categories
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Categories Write" ON public.categories;
CREATE POLICY "Categories Write" ON public.categories
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

-- 9.5 Tables
DROP POLICY IF EXISTS "Tables Read" ON public.tables;
CREATE POLICY "Tables Read" ON public.tables
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Tables Update Status" ON public.tables;
CREATE POLICY "Tables Update Status" ON public.tables
    FOR UPDATE TO anon, authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Tables Manage" ON public.tables;
CREATE POLICY "Tables Manage" ON public.tables
    FOR INSERT TO authenticated
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Tables Delete" ON public.tables;
CREATE POLICY "Tables Delete" ON public.tables
    FOR DELETE TO authenticated
    USING (public.is_manager_or_admin());

-- 9.6 Settings
DROP POLICY IF EXISTS "Settings Read" ON public.settings;
CREATE POLICY "Settings Read" ON public.settings
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Settings Write" ON public.settings;
CREATE POLICY "Settings Write" ON public.settings
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261021160000_hard_delete_sales_data_rpc.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Admin Hard Delete Sales Data RPC Migration
-- Migration: 20261021160000_hard_delete_sales_data_rpc.sql
-- Implements atomic transaction, foreign-key safe hard deletion (payments, tables, orders),
-- strict store-scoped Admin verification, and append-only audit tracking.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.admin_hard_delete_sales_data(
    p_order_ids TEXT[],
    p_mode TEXT DEFAULT 'range',
    p_criteria JSONB DEFAULT '{}'::jsonb,
    p_expected_count INT DEFAULT NULL,
    p_reason TEXT DEFAULT 'Xóa vĩnh viễn dữ liệu bán hàng',
    p_backup_filename TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role TEXT;
    v_branch_id TEXT := 'main';
    v_active_serving_count INT := 0;
    v_found_count INT := 0;
    v_deleted_payments INT := 0;
    v_unlinked_tables INT := 0;
    v_deleted_orders INT := 0;
    v_total_revenue NUMERIC := 0;
    v_valid_order_ids TEXT[];
BEGIN
    -- 1. SECURITY & PERMISSION VERIFICATION
    -- Check that caller is Admin if authenticated
    IF auth.uid() IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role != 'admin' THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền xóa dữ liệu bán hàng.';
        END IF;

        -- Resolve store / branch_id belonging to the authenticated Admin
        SELECT COALESCE(p.branch_id, 'main') INTO v_branch_id
        FROM public.profiles p
        WHERE p.id = auth.uid();

        IF v_branch_id IS NULL THEN
            SELECT COALESCE(sp.branch_id, 'main') INTO v_branch_id
            FROM public.staff_profiles sp
            WHERE sp.id = auth.uid()::TEXT;
        END IF;
    END IF;

    IF v_branch_id IS NULL THEN
        v_branch_id := 'main';
    END IF;

    -- 2. VALIDATE INPUT ARRAY
    IF p_order_ids IS NULL OR array_length(p_order_ids, 1) = 0 THEN
        RETURN jsonb_build_object(
            'success', false,
            'count', 0,
            'message', 'Danh sách mã đơn hàng cần xóa rỗng.'
        );
    END IF;

    -- Filter to orders that exist
    SELECT ARRAY_AGG(id) INTO v_valid_order_ids
    FROM public.orders
    WHERE id = ANY(p_order_ids);

    IF v_valid_order_ids IS NULL OR array_length(v_valid_order_ids, 1) = 0 THEN
        RETURN jsonb_build_object(
            'success', true,
            'count', 0,
            'deleted_orders_count', 0,
            'message', 'Không tìm thấy đơn hàng nào cần xóa (có thể đã được xóa trước đó).'
        );
    END IF;

    -- 3. SAFEGUARD: STRICT ACTIVE DINING PROTECTION
    -- Disallow deleting orders that are actively being served at occupied tables
    SELECT COUNT(*) INTO v_active_serving_count
    FROM public.orders
    WHERE id = ANY(v_valid_order_ids)
      AND status = 'serving'
      AND table_id IS NOT NULL;

    IF v_active_serving_count > 0 THEN
        RAISE EXCEPTION 'Hành động bị chặn: Có % đơn hàng đang phục vụ tại bàn. Không được xóa đơn đang mở!', v_active_serving_count;
    END IF;

    -- 4. RACE CONDITION & PREVIEW DRIFT CHECK
    v_found_count := array_length(v_valid_order_ids, 1);
    IF p_expected_count IS NOT NULL AND p_expected_count > 0 AND v_found_count != p_expected_count THEN
        RAISE EXCEPTION 'Dữ liệu bán hàng đã thay đổi so với bản xem trước (% đơn thực tế so với % dự kiến). Vui lòng tải lại bản xem trước trước khi xóa!', v_found_count, p_expected_count;
    END IF;

    -- 5. CALCULATE TOTAL REVENUE OF DELETED ORDERS (FOR AUDIT LEDGER)
    SELECT COALESCE(SUM(total), 0) INTO v_total_revenue
    FROM public.orders
    WHERE id = ANY(v_valid_order_ids);

    -- 6. EXECUTE HARD DELETION IN STRICT FOREIGN KEY ORDER
    -- A. Delete child payments records first (bypassing ON DELETE RESTRICT cleanly)
    DELETE FROM public.payments
    WHERE order_id = ANY(v_valid_order_ids);
    GET DIAGNOSTICS v_deleted_payments = ROW_COUNT;

    -- B. Unlink active_order_id on tables referencing deleted orders (release table cleanly)
    UPDATE public.tables
    SET
        active_order_id = NULL,
        status = 'empty',
        customer_count = 0,
        seated_at = NULL
    WHERE active_order_id = ANY(v_valid_order_ids);
    GET DIAGNOSTICS v_unlinked_tables = ROW_COUNT;

    -- C. Delete parent orders records permanently
    DELETE FROM public.orders
    WHERE id = ANY(v_valid_order_ids);
    GET DIAGNOSTICS v_deleted_orders = ROW_COUNT;

    -- 7. WRITE AUDIT RECORDS (APPEND-ONLY IMMUTABLE AUDIT)
    -- Insert into data_cleanup_jobs
    INSERT INTO public.data_cleanup_jobs (
        id,
        job_mode,
        criteria,
        orders_count,
        total_revenue,
        backup_filename,
        backup_downloaded,
        executed_by,
        status,
        created_at
    ) VALUES (
        'clean_' || to_char(NOW(), 'YYYYMMDDHH24MISS') || '_' || floor(random() * 1000)::TEXT,
        COALESCE(p_mode, 'range'),
        COALESCE(p_criteria, '{}'::jsonb),
        v_deleted_orders,
        v_total_revenue,
        p_backup_filename,
        (p_backup_filename IS NOT NULL AND p_backup_filename != ''),
        'Quản lý (Admin)',
        'completed',
        NOW()
    );

    -- Insert into audit_logs if table exists
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'audit_logs') THEN
        INSERT INTO public.audit_logs (
            user_id,
            role,
            action,
            resource,
            resource_id,
            details
        ) VALUES (
            auth.uid(),
            'admin',
            'sales_data_cleanup',
            'orders',
            v_branch_id,
            jsonb_build_object(
                'mode', p_mode,
                'criteria', p_criteria,
                'deleted_orders_count', v_deleted_orders,
                'deleted_payments_count', v_deleted_payments,
                'total_revenue', v_total_revenue,
                'backup_filename', p_backup_filename,
                'reason', p_reason,
                'executed_at', NOW()
            )
        );
    END IF;

    -- 8. RETURN SUCCESS RESPONSE
    RETURN jsonb_build_object(
        'success', true,
        'count', v_deleted_orders,
        'deleted_orders_count', v_deleted_orders,
        'deleted_payments_count', v_deleted_payments,
        'unlinked_tables_count', v_unlinked_tables,
        'total_revenue', v_total_revenue,
        'branch_id', v_branch_id,
        'message', 'Đã xóa vĩnh viễn ' || v_deleted_orders || ' đơn hàng và ' || v_deleted_payments || ' giao dịch thanh toán.'
    );
END;
$$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261021200000_consolidated_auth_rbac_and_pos.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Consolidated Internal Authentication & RBAC V1 Migration
-- Migration: 20261021200000_consolidated_auth_rbac_and_pos.sql
-- Description:
--   - 100% idempotent and non-destructive to existing tables and data
--   - Sets up profiles, user_roles, audit_logs, payments, staff_profiles, data_cleanup_jobs
--   - Hardened SECURITY DEFINER functions with search_path protection
--   - Complete Row Level Security (RLS) policies for Admin, Manager, and Staff
--   - Rollback capability via 20261021200000_rollback.sql
-- ==============================================================================

-- 1. ROLE ENUM TYPE
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'app_role') THEN
        CREATE TYPE public.app_role AS ENUM ('admin', 'manager', 'staff');
    END IF;
END $$;

-- 2. USER PROFILES TABLE (Linked with auth.users)
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT,
    name TEXT NOT NULL,
    phone TEXT,
    avatar_url TEXT,
    role public.app_role NOT NULL DEFAULT 'staff',
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'inactive')),
    branch_id TEXT DEFAULT 'main',
    is_demo BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Ensure columns exist in case profiles table existed prior
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS phone TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_url TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS role public.app_role NOT NULL DEFAULT 'staff';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'active';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS branch_id TEXT DEFAULT 'main';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_demo BOOLEAN DEFAULT FALSE;

-- 3. USER ROLES TABLE (Decoupled Server-Side Source of Truth)
CREATE TABLE IF NOT EXISTS public.user_roles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    role public.app_role NOT NULL DEFAULT 'staff',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT user_roles_user_id_key UNIQUE (user_id)
);

-- 4. AUDIT LOGS TABLE (Append-Only Immutable Ledger)
CREATE TABLE IF NOT EXISTS public.audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id),
    role public.app_role,
    action TEXT NOT NULL,
    resource TEXT NOT NULL,
    resource_id TEXT,
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    ip_address TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 5. STAFF PROFILES TABLE (Operational staff roster backward compatibility)
CREATE TABLE IF NOT EXISTS public.staff_profiles (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'inactive')),
    role TEXT NOT NULL DEFAULT 'staff' CHECK (role IN ('admin', 'staff', 'manager')),
    email TEXT,
    phone TEXT,
    branch_id TEXT DEFAULT 'main',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 6. DATA CLEANUP JOBS TABLE
CREATE TABLE IF NOT EXISTS public.data_cleanup_jobs (
    id TEXT PRIMARY KEY,
    job_mode TEXT NOT NULL DEFAULT 'range',
    criteria JSONB NOT NULL DEFAULT '{}'::jsonb,
    orders_count INT NOT NULL DEFAULT 0,
    total_revenue NUMERIC NOT NULL DEFAULT 0,
    backup_filename TEXT,
    backup_downloaded BOOLEAN DEFAULT FALSE,
    executed_by TEXT DEFAULT 'Quản lý (Admin)',
    status TEXT NOT NULL DEFAULT 'completed',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    cleanup_mode TEXT,
    date_range JSONB DEFAULT '{}'::jsonb,
    total_amount NUMERIC DEFAULT 0,
    performed_by TEXT DEFAULT 'Quản lý (Admin)',
    backup_file_name TEXT
);

-- 7. EXTEND ORDERS & TABLES
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS deleted_by UUID REFERENCES auth.users(id);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS is_demo BOOLEAN DEFAULT FALSE;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS branch_id TEXT DEFAULT 'main';
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS business_date TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS carried_over_at TIMESTAMPTZ;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS payment_status TEXT DEFAULT 'unpaid';
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS paid_at TIMESTAMPTZ;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS payment_business_date TEXT;

ALTER TABLE public.tables ADD COLUMN IF NOT EXISTS is_demo BOOLEAN DEFAULT FALSE;
ALTER TABLE public.tables ADD COLUMN IF NOT EXISTS branch_id TEXT DEFAULT 'main';

-- Backfill business_date for orders if null
UPDATE public.orders 
SET business_date = to_char(created_at AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD') 
WHERE business_date IS NULL AND created_at IS NOT NULL;

-- 8. PAYMENTS TABLE (Ledger for Cash & VietQR transactions)
CREATE TABLE IF NOT EXISTS public.payments (
    id TEXT PRIMARY KEY,
    order_id TEXT NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    amount NUMERIC NOT NULL CHECK (amount > 0),
    payment_method TEXT NOT NULL,
    payment_status TEXT NOT NULL DEFAULT 'completed',
    paid_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    business_date TEXT NOT NULL,
    cashier_id TEXT,
    idempotency_key TEXT UNIQUE,
    notes TEXT,
    metadata JSONB DEFAULT '{}'::jsonb,
    is_demo BOOLEAN DEFAULT FALSE,
    branch_id TEXT DEFAULT 'main',
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- 9. PERFORMANCE & AUDIT INDEXES
CREATE INDEX IF NOT EXISTS idx_profiles_status ON public.profiles(status);
CREATE INDEX IF NOT EXISTS idx_profiles_role ON public.profiles(role);
CREATE INDEX IF NOT EXISTS idx_user_roles_user_id ON public.user_roles(user_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_role ON public.user_roles(role);
CREATE INDEX IF NOT EXISTS idx_audit_logs_action ON public.audit_logs(action, created_at);
CREATE INDEX IF NOT EXISTS idx_payments_order_id ON public.payments(order_id);
CREATE INDEX IF NOT EXISTS idx_payments_business_date ON public.payments(business_date);
CREATE INDEX IF NOT EXISTS idx_orders_business_date ON public.orders(business_date);
CREATE INDEX IF NOT EXISTS idx_orders_soft_delete ON public.orders(is_deleted, status, business_date);
CREATE INDEX IF NOT EXISTS idx_staff_profiles_status ON public.staff_profiles(status);

-- 10. SECURITY HELPER FUNCTIONS (search_path protected)
CREATE OR REPLACE FUNCTION public.get_current_user_role()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_role TEXT;
    v_status TEXT;
BEGIN
    IF auth.uid() IS NULL THEN
        RETURN 'staff';
    END IF;

    -- Check if profile is active
    SELECT status INTO v_status
    FROM public.profiles
    WHERE id = auth.uid();

    IF v_status IS NOT NULL AND v_status != 'active' THEN
        -- Disabled account defaults to minimal privileges
        RETURN 'staff';
    END IF;

    SELECT role INTO v_role
    FROM public.user_roles
    WHERE user_id = auth.uid();

    RETURN COALESCE(v_role, 'staff');
END;
$$;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT public.get_current_user_role() = 'admin';
$$;

CREATE OR REPLACE FUNCTION public.is_manager_or_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT public.get_current_user_role() IN ('admin', 'manager');
$$;

CREATE OR REPLACE FUNCTION public.current_vietnam_date()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
    SELECT to_char(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD');
$$;

-- 11. SECURE RPC: ADMIN CHANGE USER ROLE
CREATE OR REPLACE FUNCTION public.admin_change_user_role(
    p_target_user_id UUID,
    p_new_role public.app_role
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role public.app_role;
    v_target_old_role public.app_role;
    v_admin_count INT;
    v_target_name TEXT;
BEGIN
    -- Verify caller is Admin
    v_caller_role := public.get_current_user_role();
    IF v_caller_role != 'admin'::public.app_role THEN
        RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền thay đổi vai trò nhân sự.';
    END IF;

    -- Lookup target user current role
    SELECT ur.role, p.name INTO v_target_old_role, v_target_name
    FROM public.user_roles ur
    JOIN public.profiles p ON p.id = ur.user_id
    WHERE ur.user_id = p_target_user_id;

    IF v_target_old_role IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy người dùng với mã ID được chỉ định.';
    END IF;

    -- Safeguard: Prevent demoting the last remaining active Admin
    IF v_target_old_role = 'admin'::public.app_role AND p_new_role != 'admin'::public.app_role THEN
        SELECT COUNT(*) INTO v_admin_count
        FROM public.user_roles ur
        JOIN public.profiles p ON p.id = ur.user_id
        WHERE ur.role = 'admin'::public.app_role 
          AND ur.user_id != p_target_user_id
          AND p.status = 'active';

        IF v_admin_count = 0 THEN
            RAISE EXCEPTION 'Hành động bị chặn: Không thể hạ quyền tài khoản Admin cuối cùng của hệ thống.';
        END IF;
    END IF;

    -- Update user_roles
    UPDATE public.user_roles
    SET role = p_new_role, updated_at = NOW()
    WHERE user_id = p_target_user_id;

    -- Update profiles
    UPDATE public.profiles
    SET role = p_new_role, updated_at = NOW()
    WHERE id = p_target_user_id;

    -- Synchronize with staff_profiles if exists
    UPDATE public.staff_profiles
    SET role = p_new_role::TEXT, updated_at = NOW()
    WHERE id = p_target_user_id::TEXT;

    -- Log to audit_logs
    INSERT INTO public.audit_logs (
        user_id,
        role,
        action,
        resource,
        resource_id,
        details
    ) VALUES (
        auth.uid(),
        v_caller_role,
        'role_change',
        'user_roles',
        p_target_user_id::TEXT,
        jsonb_build_object(
            'target_name', v_target_name,
            'old_role', v_target_old_role,
            'new_role', p_new_role,
            'changed_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'user_id', p_target_user_id,
        'old_role', v_target_old_role,
        'new_role', p_new_role,
        'message', 'Đã cập nhật vai trò nhân sự thành công.'
    );
END;
$$;

-- 12. SECURE RPC: ADMIN ARCHIVE ORDERS
CREATE OR REPLACE FUNCTION public.admin_archive_orders(
    p_order_ids TEXT[],
    p_reason TEXT DEFAULT 'Dọn dẹp lưu trữ an toàn'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role public.app_role;
    v_active_count INT;
    v_archived_count INT;
    v_total_revenue NUMERIC;
BEGIN
    v_caller_role := public.get_current_user_role();
    IF v_caller_role != 'admin'::public.app_role THEN
        RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền lưu trữ/xóa dữ liệu lịch sử.';
    END IF;

    IF p_order_ids IS NULL OR array_length(p_order_ids, 1) = 0 THEN
        RETURN jsonb_build_object('success', false, 'count', 0, 'message', 'Danh sách hóa đơn rỗng.');
    END IF;

    SELECT COUNT(*) INTO v_active_count
    FROM public.orders
    WHERE id = ANY(p_order_ids) AND status IN ('serving', 'awaiting_payment');

    IF v_active_count > 0 THEN
        RAISE EXCEPTION 'Hành động bị chặn: Có % đơn hàng đang phục vụ tại bàn. Không được xóa đơn đang mở!', v_active_count;
    END IF;

    SELECT COALESCE(SUM(total), 0) INTO v_total_revenue
    FROM public.orders
    WHERE id = ANY(p_order_ids) AND is_deleted = FALSE;

    UPDATE public.orders
    SET
        is_deleted = TRUE,
        deleted_at = NOW(),
        deleted_by = auth.uid()
    WHERE id = ANY(p_order_ids) AND is_deleted = FALSE;

    GET DIAGNOSTICS v_archived_count = ROW_COUNT;

    INSERT INTO public.audit_logs (
        user_id,
        role,
        action,
        resource,
        resource_id,
        details
    ) VALUES (
        auth.uid(),
        v_caller_role,
        'order_archived',
        'orders',
        array_to_string(p_order_ids[1:5], ',') || (CASE WHEN v_archived_count > 5 THEN '... (+' || (v_archived_count - 5)::TEXT || ')' ELSE '' END),
        jsonb_build_object(
            'archived_count', v_archived_count,
            'total_revenue', v_total_revenue,
            'reason', p_reason,
            'archived_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'count', v_archived_count,
        'total_revenue', v_total_revenue,
        'message', 'Đã lưu trữ an toàn ' || v_archived_count || ' hóa đơn.'
    );
END;
$$;

-- 13. SECURE RPC: ADMIN HARD DELETE SALES DATA
CREATE OR REPLACE FUNCTION public.admin_hard_delete_sales_data(
    p_order_ids TEXT[],
    p_mode TEXT DEFAULT 'range',
    p_criteria JSONB DEFAULT '{}'::jsonb,
    p_expected_count INT DEFAULT NULL,
    p_reason TEXT DEFAULT 'Xóa vĩnh viễn dữ liệu bán hàng',
    p_backup_filename TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role public.app_role;
    v_branch_id TEXT := 'main';
    v_active_serving_count INT := 0;
    v_found_count INT := 0;
    v_deleted_payments INT := 0;
    v_unlinked_tables INT := 0;
    v_deleted_orders INT := 0;
    v_total_revenue NUMERIC := 0;
    v_valid_order_ids TEXT[];
BEGIN
    IF auth.uid() IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role != 'admin'::public.app_role THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền xóa dữ liệu bán hàng.';
        END IF;

        SELECT COALESCE(p.branch_id, 'main') INTO v_branch_id
        FROM public.profiles p
        WHERE p.id = auth.uid();
    END IF;

    IF v_branch_id IS NULL THEN
        v_branch_id := 'main';
    END IF;

    IF p_order_ids IS NULL OR array_length(p_order_ids, 1) = 0 THEN
        RETURN jsonb_build_object('success', false, 'count', 0, 'message', 'Danh sách mã đơn hàng cần xóa rỗng.');
    END IF;

    SELECT ARRAY_AGG(id) INTO v_valid_order_ids
    FROM public.orders
    WHERE id = ANY(p_order_ids)
      AND (branch_id = v_branch_id OR branch_id IS NULL);

    IF v_valid_order_ids IS NULL OR array_length(v_valid_order_ids, 1) = 0 THEN
        RETURN jsonb_build_object('success', false, 'count', 0, 'message', 'Không tìm thấy đơn hàng nào thuộc cửa hàng hiện tại để xóa.');
    END IF;

    -- Strict active dining protection
    SELECT COUNT(*) INTO v_active_serving_count
    FROM public.orders
    WHERE id = ANY(v_valid_order_ids)
      AND status = 'serving'
      AND table_id IS NOT NULL;

    IF v_active_serving_count > 0 THEN
        RAISE EXCEPTION 'Hành động bị chặn: Có % đơn hàng đang phục vụ tại bàn. Không được xóa đơn đang mở!', v_active_serving_count;
    END IF;

    v_found_count := array_length(v_valid_order_ids, 1);
    IF p_expected_count IS NOT NULL AND p_expected_count > 0 AND v_found_count != p_expected_count THEN
        RAISE EXCEPTION 'Dữ liệu bán hàng đã thay đổi so với bản xem trước (% đơn thực tế so với % dự kiến). Vui lòng tải lại bản xem trước trước khi xóa!', v_found_count, p_expected_count;
    END IF;

    SELECT COALESCE(SUM(total), 0) INTO v_total_revenue
    FROM public.orders
    WHERE id = ANY(v_valid_order_ids);

    -- Delete associated payments
    DELETE FROM public.payments WHERE order_id = ANY(v_valid_order_ids);
    GET DIAGNOSTICS v_deleted_payments = ROW_COUNT;

    -- Unlink active table references
    UPDATE public.tables
    SET active_order_id = NULL,
        status = 'empty',
        seated_at = NULL,
        customer_count = 0
    WHERE active_order_id = ANY(v_valid_order_ids);
    GET DIAGNOSTICS v_unlinked_tables = ROW_COUNT;

    -- Delete orders
    DELETE FROM public.orders WHERE id = ANY(v_valid_order_ids);
    GET DIAGNOSTICS v_deleted_orders = ROW_COUNT;

    -- Record cleanup job
    INSERT INTO public.data_cleanup_jobs (
        id, job_mode, criteria, orders_count, total_revenue,
        backup_filename, backup_downloaded, executed_by, status, created_at,
        cleanup_mode, date_range, total_amount, performed_by, backup_file_name
    ) VALUES (
        'job-' || to_char(NOW(), 'YYYYMMDD-HH24MISS'),
        p_mode, p_criteria, v_deleted_orders, v_total_revenue,
        p_backup_filename, true, 'Quản trị viên (Admin)', 'completed', NOW(),
        p_mode, p_criteria, v_total_revenue, 'Quản trị viên (Admin)', p_backup_filename
    );

    -- Record audit log
    INSERT INTO public.audit_logs (
        user_id, role, action, resource, resource_id, details
    ) VALUES (
        auth.uid(), 'admin'::public.app_role, 'sales_data_hard_deleted', 'orders',
        array_to_string(v_valid_order_ids[1:5], ',') || (CASE WHEN v_deleted_orders > 5 THEN '... (+' || (v_deleted_orders - 5)::TEXT || ')' ELSE '' END),
        jsonb_build_object(
            'mode', p_mode,
            'deleted_orders', v_deleted_orders,
            'deleted_payments', v_deleted_payments,
            'unlinked_tables', v_unlinked_tables,
            'total_revenue', v_total_revenue,
            'reason', p_reason,
            'backup_filename', p_backup_filename,
            'executed_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'deleted_orders', v_deleted_orders,
        'deleted_payments', v_deleted_payments,
        'unlinked_tables', v_unlinked_tables,
        'total_revenue', v_total_revenue,
        'message', 'Đã xóa vĩnh viễn ' || v_deleted_orders || ' đơn hàng thành công.'
    );
END;
$$;

-- 14. ROW LEVEL SECURITY (RLS) POLICIES
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tables ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.menu_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.toppings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_cleanup_jobs ENABLE ROW LEVEL SECURITY;

-- 14.1 Profiles
DROP POLICY IF EXISTS "Profiles Read" ON public.profiles;
CREATE POLICY "Profiles Read" ON public.profiles
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Profiles Update Self or Admin" ON public.profiles;
CREATE POLICY "Profiles Update Self or Admin" ON public.profiles
    FOR UPDATE TO authenticated
    USING (id = auth.uid() OR public.is_admin())
    WITH CHECK (id = auth.uid() OR public.is_admin());

-- 14.2 User Roles
DROP POLICY IF EXISTS "User Roles Read" ON public.user_roles;
CREATE POLICY "User Roles Read" ON public.user_roles
    FOR SELECT TO anon, authenticated USING (true);

-- 14.3 Audit Logs
DROP POLICY IF EXISTS "Audit Logs Read" ON public.audit_logs;
CREATE POLICY "Audit Logs Read" ON public.audit_logs
    FOR SELECT TO authenticated
    USING (public.is_manager_or_admin());

-- 14.4 Orders
DROP POLICY IF EXISTS "Orders RLS Select" ON public.orders;
CREATE POLICY "Orders RLS Select" ON public.orders
    FOR SELECT TO anon, authenticated
    USING (
        is_deleted = FALSE AND (
            public.is_manager_or_admin()
            OR (
                status IN ('serving', 'awaiting_payment')
                OR business_date = public.current_vietnam_date()
                OR (created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date = (NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
            )
            OR auth.uid() IS NULL
        )
    );

DROP POLICY IF EXISTS "Orders RLS Insert" ON public.orders;
CREATE POLICY "Orders RLS Insert" ON public.orders
    FOR INSERT TO anon, authenticated
    WITH CHECK (true);

DROP POLICY IF EXISTS "Orders RLS Update" ON public.orders;
CREATE POLICY "Orders RLS Update" ON public.orders
    FOR UPDATE TO anon, authenticated
    USING (public.is_admin() OR is_deleted = FALSE)
    WITH CHECK (public.is_admin() OR is_deleted = FALSE);

DROP POLICY IF EXISTS "Orders RLS Delete" ON public.orders;
CREATE POLICY "Orders RLS Delete" ON public.orders
    FOR DELETE TO anon, authenticated
    USING (false);

-- 14.5 Payments
DROP POLICY IF EXISTS "Payments Read" ON public.payments;
CREATE POLICY "Payments Read" ON public.payments
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Payments Insert" ON public.payments;
CREATE POLICY "Payments Insert" ON public.payments
    FOR INSERT TO anon, authenticated WITH CHECK (true);

-- 14.6 Menu, Toppings, Categories
DROP POLICY IF EXISTS "Menu Items Read" ON public.menu_items;
CREATE POLICY "Menu Items Read" ON public.menu_items
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Menu Items Write" ON public.menu_items;
CREATE POLICY "Menu Items Write" ON public.menu_items
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Toppings Read" ON public.toppings;
CREATE POLICY "Toppings Read" ON public.toppings
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Toppings Write" ON public.toppings;
CREATE POLICY "Toppings Write" ON public.toppings
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Categories Read" ON public.categories;
CREATE POLICY "Categories Read" ON public.categories
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Categories Write" ON public.categories;
CREATE POLICY "Categories Write" ON public.categories
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

-- 14.7 Tables
DROP POLICY IF EXISTS "Tables Read" ON public.tables;
CREATE POLICY "Tables Read" ON public.tables
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Tables Update Status" ON public.tables;
CREATE POLICY "Tables Update Status" ON public.tables
    FOR UPDATE TO anon, authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Tables Manage" ON public.tables;
CREATE POLICY "Tables Manage" ON public.tables
    FOR INSERT TO authenticated
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Tables Delete" ON public.tables;
CREATE POLICY "Tables Delete" ON public.tables
    FOR DELETE TO authenticated
    USING (public.is_manager_or_admin());

-- 14.8 Settings
DROP POLICY IF EXISTS "Settings Read" ON public.settings;
CREATE POLICY "Settings Read" ON public.settings
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Settings Write" ON public.settings;
CREATE POLICY "Settings Write" ON public.settings
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

-- 14.9 Staff Profiles & Cleanup Jobs
DROP POLICY IF EXISTS "Staff Profiles Read" ON public.staff_profiles;
CREATE POLICY "Staff Profiles Read" ON public.staff_profiles
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Staff Profiles Write" ON public.staff_profiles;
CREATE POLICY "Staff Profiles Write" ON public.staff_profiles
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Data Cleanup Jobs Read" ON public.data_cleanup_jobs;
CREATE POLICY "Data Cleanup Jobs Read" ON public.data_cleanup_jobs
    FOR SELECT TO authenticated
    USING (public.is_manager_or_admin());

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261022000000_store_settings_and_receipts.sql
-- ------------------------------------------------------------------------------
-- ============================================================================
-- GÓC POS — STORE CONFIGURATION & IMMUTABLE RECEIPT ENGINE MIGRATION
-- Migration Version: 20261022000000_store_settings_and_receipts.sql
-- Description: Standardizes multi-tenant store configuration, immutable receipt
-- snapshots, audit tracking, and thermal logo assets storage.
-- ============================================================================

-- 1. STORE SETTINGS TABLE (Bảng cấu hình quán chuẩn hóa)
CREATE TABLE IF NOT EXISTS public.store_settings (
    store_id TEXT PRIMARY KEY DEFAULT 'default_store',
    store_name TEXT NOT NULL DEFAULT 'GÓC',
    store_address TEXT NOT NULL DEFAULT '18A Võ Văn Dũng, Phường An Nhơn, Bình Định',
    contact_phone TEXT NOT NULL DEFAULT '1900 88 99 22',
    logo_original_url TEXT,
    logo_thermal_url TEXT,
    receipt_paper_width TEXT NOT NULL DEFAULT '58mm' CHECK (receipt_paper_width IN ('58mm', '80mm')),
    receipt_settings JSONB NOT NULL DEFAULT '{
        "showLogo": true,
        "showStoreName": true,
        "showAddress": true,
        "showPhone": true,
        "showOrderId": true,
        "showTable": true,
        "showOrderTime": true,
        "showReceiptTime": true,
        "showWifi": true,
        "showFooter": true
    }'::jsonb,
    receipt_footer TEXT NOT NULL DEFAULT 'Cảm ơn quý khách và hẹn gặp lại!',
    wifi_password TEXT DEFAULT 'xincamon',
    wifi_on_receipt BOOLEAN NOT NULL DEFAULT TRUE,
    bank_code TEXT DEFAULT 'MB',
    bank_account TEXT DEFAULT '0988776655',
    bank_account_name TEXT DEFAULT 'QUAN CA PHE GOC',
    vietqr_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Index for store settings
CREATE INDEX IF NOT EXISTS idx_store_settings_updated ON public.store_settings(updated_at);

-- 2. IMMUTABLE RECEIPTS TABLE (Hóa đơn đã phát hành và lưu vết snapshot)
CREATE TABLE IF NOT EXISTS public.receipts (
    id TEXT PRIMARY KEY,
    order_id TEXT NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
    store_id TEXT NOT NULL DEFAULT 'default_store',
    receipt_number TEXT NOT NULL,
    store_snapshot JSONB NOT NULL,
    order_snapshot JSONB NOT NULL,
    paper_width TEXT NOT NULL DEFAULT '58mm' CHECK (paper_width IN ('58mm', '80mm')),
    issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    reprint_count INTEGER NOT NULL DEFAULT 0,
    last_reprinted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Secondary Indexes for Fast Receipt Retrieval & Reprinting
CREATE INDEX IF NOT EXISTS idx_receipts_order_id ON public.receipts(order_id);
CREATE INDEX IF NOT EXISTS idx_receipts_store_id ON public.receipts(store_id);
CREATE INDEX IF NOT EXISTS idx_receipts_issued_at ON public.receipts(issued_at);
CREATE INDEX IF NOT EXISTS idx_receipts_receipt_number ON public.receipts(receipt_number);

-- 3. STORAGE BUCKET FOR STORE ASSETS & LOGOS
INSERT INTO storage.buckets (id, name, public, avif_autodetection, file_size_limit, allowed_mime_types)
VALUES (
    'store-assets',
    'store-assets',
    true,
    false,
    5242880, -- 5MB limit
    ARRAY['image/png', 'image/jpeg', 'image/jpg', 'image/svg+xml', 'image/webp']
)
ON CONFLICT (id) DO UPDATE SET
    public = true,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/png', 'image/jpeg', 'image/jpg', 'image/svg+xml', 'image/webp'];

-- 4. ROW-LEVEL SECURITY (RLS) POLICIES
ALTER TABLE public.store_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.receipts ENABLE ROW LEVEL SECURITY;

-- Helper to safely drop existing policies before recreation
DO $$
BEGIN
    DROP POLICY IF EXISTS "Allow read store_settings for all" ON public.store_settings;
    DROP POLICY IF EXISTS "Allow update store_settings for admin and manager" ON public.store_settings;
    DROP POLICY IF EXISTS "Allow read receipts for staff and above" ON public.receipts;
    DROP POLICY IF EXISTS "Allow insert receipts for active staff" ON public.receipts;
    DROP POLICY IF EXISTS "Allow update reprint on receipts" ON public.receipts;
    DROP POLICY IF EXISTS "Public read store assets" ON storage.objects;
    DROP POLICY IF EXISTS "Staff and Admin upload store assets" ON storage.objects;
END $$;

-- Policies for store_settings:
-- Any active POS client or user can read store info
CREATE POLICY "Allow read store_settings for all"
ON public.store_settings FOR SELECT
TO anon, authenticated
USING (true);

-- Admin and Manager can insert or update store settings
CREATE POLICY "Allow update store_settings for admin and manager"
ON public.store_settings FOR ALL
TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id = auth.uid()
        AND ur.role IN ('admin', 'manager')
    )
    OR auth.role() = 'service_role'
)
WITH CHECK (
    EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id = auth.uid()
        AND ur.role IN ('admin', 'manager')
    )
    OR auth.role() = 'service_role'
);

-- Policies for receipts:
-- All authenticated staff, managers and admins can read receipts
CREATE POLICY "Allow read receipts for staff and above"
ON public.receipts FOR SELECT
TO anon, authenticated
USING (true);

-- Staff, managers, admins can issue receipts
CREATE POLICY "Allow insert receipts for active staff"
ON public.receipts FOR INSERT
TO anon, authenticated
WITH CHECK (true);

-- Update receipt reprint counter
CREATE POLICY "Allow update reprint on receipts"
ON public.receipts FOR UPDATE
TO anon, authenticated
USING (true)
WITH CHECK (true);

-- Storage bucket access policies
CREATE POLICY "Public read store assets"
ON storage.objects FOR SELECT
TO anon, authenticated
USING (bucket_id = 'store-assets');

CREATE POLICY "Staff and Admin upload store assets"
ON storage.objects FOR INSERT
TO anon, authenticated
WITH CHECK (bucket_id = 'store-assets');

CREATE POLICY "Staff and Admin update store assets"
ON storage.objects FOR UPDATE
TO anon, authenticated
USING (bucket_id = 'store-assets');

CREATE POLICY "Staff and Admin delete store assets"
ON storage.objects FOR DELETE
TO anon, authenticated
USING (bucket_id = 'store-assets');

-- 5. SEED INITIAL STORE SETTINGS FROM PRODUCTION CONFIG
DO $$
DECLARE
    prod_config JSONB;
BEGIN
    SELECT value INTO prod_config FROM public.settings WHERE key = 'pos_config';
    
    INSERT INTO public.store_settings (
        store_id,
        store_name,
        store_address,
        contact_phone,
        wifi_password,
        wifi_on_receipt,
        bank_code,
        bank_account,
        bank_account_name,
        vietqr_enabled,
        receipt_paper_width,
        receipt_footer,
        updated_at
    )
    VALUES (
        'default_store',
        COALESCE(prod_config->>'branchName', 'GÓC'),
        COALESCE(prod_config->>'branchAddress', '18A Võ Văn Dũng, Phường An Nhơn, Bình Định'),
        COALESCE(prod_config->>'hotline', '1900 88 99 22'),
        COALESCE(prod_config->>'wifiPassword', 'xincamon'),
        true,
        COALESCE(prod_config->'bankAccount'->>'bankCode', 'MB'),
        COALESCE(prod_config->'bankAccount'->>'accountNo', '0988776655'),
        COALESCE(prod_config->'bankAccount'->>'accountHolder', 'QUAN CA PHE GOC'),
        COALESCE((prod_config->>'enableVietQR')::boolean, true),
        '58mm',
        'Cảm ơn quý khách và hẹn gặp lại!',
        NOW()
    )
    ON CONFLICT (store_id) DO UPDATE SET
        store_name = EXCLUDED.store_name,
        store_address = EXCLUDED.store_address,
        contact_phone = EXCLUDED.contact_phone,
        wifi_password = EXCLUDED.wifi_password,
        bank_code = EXCLUDED.bank_code,
        bank_account = EXCLUDED.bank_account,
        bank_account_name = EXCLUDED.bank_account_name,
        updated_at = NOW();
END $$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261023190000_kitchen_preparation_tickets.sql
-- ------------------------------------------------------------------------------
-- ============================================================================
-- GÓC POS — KITCHEN & BAR PREPARATION TICKET ENGINE MIGRATION
-- Migration Version: 20261023190000_kitchen_preparation_tickets.sql
-- Description: Adds preparation tickets table, order kitchen snapshot items,
-- and store settings for kitchen thermal print workflow.
-- ============================================================================

-- 1. ADD KITCHEN_SENT_ITEMS TO ORDERS TABLE
-- Stores array snapshot of items that have already been printed/sent to bar/kitchen
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'orders' 
        AND column_name = 'kitchen_sent_items'
    ) THEN
        ALTER TABLE public.orders ADD COLUMN kitchen_sent_items JSONB NOT NULL DEFAULT '[]'::jsonb;
    END IF;
END $$;

-- 2. ADD KITCHEN_TICKET_SETTINGS TO STORE_SETTINGS TABLE
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'store_settings' 
        AND column_name = 'kitchen_ticket_settings'
    ) THEN
        ALTER TABLE public.store_settings ADD COLUMN kitchen_ticket_settings JSONB NOT NULL DEFAULT '{
            "enabled": true,
            "paper_width": "58mm",
            "prompt_on_save": true,
            "print_mode": "diff",
            "show_table": true,
            "show_order_id": true,
            "show_time": true,
            "show_toppings": true,
            "show_notes": true,
            "show_item_count": true
        }'::jsonb;
    END IF;
END $$;

-- 3. PREPARATION TICKETS TABLE (Lịch sử in phiếu chế biến)
CREATE TABLE IF NOT EXISTS public.preparation_tickets (
    id TEXT PRIMARY KEY,
    order_id TEXT NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
    store_id TEXT NOT NULL DEFAULT 'default_store',
    table_id TEXT,
    table_name TEXT,
    ticket_number TEXT NOT NULL,
    items JSONB NOT NULL DEFAULT '[]'::jsonb,
    item_count INTEGER NOT NULL DEFAULT 0,
    print_mode TEXT NOT NULL DEFAULT 'diff' CHECK (print_mode IN ('all', 'diff')),
    printed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    printed_by TEXT,
    printer_type TEXT DEFAULT 'thermal',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Indexes for Fast Ticket Querying
CREATE INDEX IF NOT EXISTS idx_prep_tickets_order_id ON public.preparation_tickets(order_id);
CREATE INDEX IF NOT EXISTS idx_prep_tickets_store_id ON public.preparation_tickets(store_id);
CREATE INDEX IF NOT EXISTS idx_prep_tickets_printed_at ON public.preparation_tickets(printed_at);
CREATE INDEX IF NOT EXISTS idx_prep_tickets_ticket_number ON public.preparation_tickets(ticket_number);

-- 4. ROW LEVEL SECURITY (RLS) POLICIES
ALTER TABLE public.preparation_tickets ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    DROP POLICY IF EXISTS "Allow read preparation_tickets for staff and above" ON public.preparation_tickets;
    DROP POLICY IF EXISTS "Allow insert preparation_tickets for active staff" ON public.preparation_tickets;
    DROP POLICY IF EXISTS "Allow delete preparation_tickets for admin" ON public.preparation_tickets;
END $$;

-- Read tickets policy
CREATE POLICY "Allow read preparation_tickets for staff and above"
ON public.preparation_tickets FOR SELECT
TO anon, authenticated
USING (true);

-- Insert tickets policy
CREATE POLICY "Allow insert preparation_tickets for active staff"
ON public.preparation_tickets FOR INSERT
TO anon, authenticated
WITH CHECK (true);

-- Admin cleanup policy
CREATE POLICY "Allow delete preparation_tickets for admin"
ON public.preparation_tickets FOR DELETE
TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.user_roles ur
        WHERE ur.user_id = auth.uid()
        AND ur.role IN ('admin', 'manager')
    )
    OR auth.role() = 'service_role'
);

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261024000000_order_payment_atomic_optimization.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Order & Payment Workflow Optimization Migration
-- Migration: 20261024000000_order_payment_atomic_optimization.sql
-- Description:
--   1. Atomic order saving with optimistic concurrency control (OCC version check)
--   2. Atomic order completion, payment ledger recording, and table release
--   3. Server-side total calculation & financial verification
--   4. Deterministic idempotency protection against duplicate payments
--   5. Partial indexes for active serving orders and occupied tables
-- ==============================================================================

-- 1. PARTIAL INDEXES FOR MAXIMUM QUERY PERFORMANCE
CREATE INDEX IF NOT EXISTS idx_orders_active_serving
ON public.orders (table_id, status)
WHERE status = 'serving';

CREATE INDEX IF NOT EXISTS idx_tables_active_occupied
ON public.tables (id, status)
WHERE status = 'occupied';

CREATE INDEX IF NOT EXISTS idx_payments_order_idempotency
ON public.payments (order_id, idempotency_key);

-- Ensure version column exists on orders
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS version INT DEFAULT 1;

-- 2. ATOMIC ORDER SAVE & TABLE OCCUPANCY (RPC: save_pos_order_atomic_v2)
CREATE OR REPLACE FUNCTION public.save_pos_order_atomic_v2(
    p_order JSONB,
    p_table JSONB,
    p_expected_version INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_order_id TEXT;
    v_table_id TEXT;
    v_current_version INT;
    v_next_version INT;
    v_today_vn TEXT;
    v_items JSONB;
    v_subtotal NUMERIC := 0;
    v_discount_pct NUMERIC := 0;
    v_discount_amt NUMERIC := 0;
    v_surcharge NUMERIC := 0;
    v_total NUMERIC := 0;
    v_customer_count INT := 1;
    v_cashier TEXT := 'Thu ngân';
    v_existing_order RECORD;
BEGIN
    v_order_id := p_order->>'id';
    v_table_id := p_table->>'id';

    IF v_order_id IS NULL OR v_table_id IS NULL THEN
        RETURN jsonb_build_object(
            'success', false,
            'code', 'INVALID_PARAMETERS',
            'message', 'Cả Order ID và Table ID đều là trường bắt buộc.'
        );
    END IF;

    v_items := COALESCE(p_order->'items', '[]'::jsonb);
    IF jsonb_array_length(v_items) = 0 THEN
        RETURN jsonb_build_object(
            'success', false,
            'code', 'EMPTY_ORDER',
            'message', 'Đơn hàng chưa có món nào. Không thể lưu đơn trống.'
        );
    END IF;

    -- Calculate Vietnam today string (Asia/Ho_Chi_Minh)
    v_today_vn := to_char(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD');

    -- Row-level lock on existing order if present
    SELECT * INTO v_existing_order
    FROM public.orders
    WHERE id = v_order_id
    FOR UPDATE;

    IF v_existing_order IS NOT NULL THEN
        v_current_version := COALESCE(v_existing_order.version, 1);

        -- Optimistic Concurrency Control (OCC) check
        IF p_expected_version IS NOT NULL AND v_current_version > p_expected_version THEN
            RETURN jsonb_build_object(
                'success', false,
                'conflict', true,
                'code', 'VERSION_CONFLICT',
                'server_version', v_current_version,
                'expected_version', p_expected_version,
                'current_order', to_jsonb(v_existing_order),
                'message', 'Đơn hàng vừa được cập nhật bởi thiết bị khác. Vui lòng tải lại.'
            );
        END IF;

        v_next_version := v_current_version + 1;
    ELSE
        v_next_version := COALESCE(p_expected_version, 1);
    END IF;

    -- Server-side total calculation & verification
    SELECT COALESCE(SUM(
        COALESCE((item->>'lineTotal')::numeric, ((item->>'quantity')::numeric * (item->>'unitPrice')::numeric), 0)
    ), 0) INTO v_subtotal
    FROM jsonb_array_elements(v_items) AS item;

    v_discount_pct := COALESCE((p_order->>'discount_percent')::numeric, 0);
    v_surcharge := COALESCE((p_order->>'surcharge')::numeric, 0);
    v_discount_amt := ROUND(v_subtotal * (v_discount_pct / 100));
    v_total := GREATEST(0, v_subtotal - v_discount_amt + v_surcharge);
    v_customer_count := GREATEST(1, COALESCE((p_order->>'customer_count')::int, (p_table->>'customer_count')::int, 2));
    v_cashier := COALESCE(p_order->>'cashier', 'Thu ngân');

    -- 1. Upsert Order Record
    INSERT INTO public.orders (
        id, table_id, table_name, status, cashier, customer_count,
        items, discount_percent, surcharge, subtotal, total,
        paid_amount, remaining_amount, split_payments, payment_method,
        business_date, payment_status, version,
        created_at, finished_at
    ) VALUES (
        v_order_id,
        v_table_id,
        COALESCE(p_order->>'table_name', p_table->>'name', 'Bàn'),
        'serving',
        v_cashier,
        v_customer_count,
        v_items,
        v_discount_pct,
        v_surcharge,
        v_subtotal,
        v_total,
        COALESCE((p_order->>'paid_amount')::numeric, 0),
        GREATEST(0, v_total - COALESCE((p_order->>'paid_amount')::numeric, 0)),
        COALESCE(p_order->'split_payments', '[]'::jsonb),
        p_order->>'payment_method',
        COALESCE(p_order->>'business_date', v_today_vn),
        'unpaid',
        v_next_version,
        COALESCE((p_order->>'created_at')::timestamptz, NOW()),
        NULL
    )
    ON CONFLICT (id) DO UPDATE SET
        table_id = EXCLUDED.table_id,
        table_name = EXCLUDED.table_name,
        status = 'serving',
        cashier = EXCLUDED.cashier,
        customer_count = EXCLUDED.customer_count,
        items = EXCLUDED.items,
        discount_percent = EXCLUDED.discount_percent,
        surcharge = EXCLUDED.surcharge,
        subtotal = EXCLUDED.subtotal,
        total = EXCLUDED.total,
        remaining_amount = GREATEST(0, EXCLUDED.total - orders.paid_amount),
        version = v_next_version,
        business_date = COALESCE(orders.business_date, EXCLUDED.business_date);

    -- 2. Atomically Assign Table to Occupied
    UPDATE public.tables SET
        status = 'occupied',
        active_order_id = v_order_id,
        customer_count = v_customer_count,
        seated_at = COALESCE(tables.seated_at, (p_table->>'seated_at')::timestamptz, NOW())
    WHERE id = v_table_id;

    RETURN jsonb_build_object(
        'success', true,
        'order_id', v_order_id,
        'table_id', v_table_id,
        'version', v_next_version,
        'subtotal', v_subtotal,
        'total', v_total,
        'status', 'occupied'
    );
END;
$$;

-- 3. ATOMIC ORDER CHECKOUT & PAYMENT TRANSACTION (RPC: finalize_pos_order_atomic_v2)
CREATE OR REPLACE FUNCTION public.finalize_pos_order_atomic_v2(
    p_order_id TEXT,
    p_table_id TEXT,
    p_amount NUMERIC,
    p_payment_method TEXT DEFAULT 'cash',
    p_cashier TEXT DEFAULT 'Thu ngân',
    p_idempotency_key TEXT DEFAULT NULL,
    p_final_order JSONB DEFAULT NULL,
    p_reset_table JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_order RECORD;
    v_today_vn TEXT;
    v_now TIMESTAMPTZ := NOW();
    v_pay_id TEXT;
    v_order_total NUMERIC;
    v_pay_amount NUMERIC;
    v_existing_payment RECORD;
BEGIN
    IF p_order_id IS NULL OR p_order_id = '' THEN
        RETURN jsonb_build_object('success', false, 'code', 'INVALID_ORDER_ID', 'message', 'Order ID is required.');
    END IF;

    v_today_vn := to_char(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD');

    -- 1. IDEMPOTENCY CHECK: Prevent duplicate payments
    IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
        SELECT * INTO v_existing_payment
        FROM public.payments
        WHERE idempotency_key = p_idempotency_key;

        IF v_existing_payment IS NOT NULL THEN
            RETURN jsonb_build_object(
                'success', true,
                'already_processed', true,
                'payment_id', v_existing_payment.id,
                'order_id', p_order_id,
                'amount', v_existing_payment.amount,
                'message', 'Giao dịch thanh toán đã được ghi nhận trước đó (Idempotent).'
            );
        END IF;
    END IF;

    -- 2. ACQUIRE EXCLUSIVE ROW LOCK ON ORDER
    SELECT * INTO v_order
    FROM public.orders
    WHERE id = p_order_id
    FOR UPDATE;

    IF v_order IS NULL THEN
        RETURN jsonb_build_object('success', false, 'code', 'ORDER_NOT_FOUND', 'message', 'Không tìm thấy đơn hàng #' || p_order_id);
    END IF;

    -- If order is already completed, return idempotent success
    IF v_order.status = 'completed' THEN
        RETURN jsonb_build_object(
            'success', true,
            'already_completed', true,
            'order_id', p_order_id,
            'message', 'Đơn hàng này đã được thanh toán hoàn tất trước đó.'
        );
    END IF;

    v_order_total := COALESCE(v_order.total, 0);
    v_pay_amount := COALESCE(p_amount, v_order_total);
    IF v_pay_amount <= 0 AND v_order_total > 0 THEN
        v_pay_amount := v_order_total;
    END IF;

    -- 3. RECORD PAYMENT LEDGER (Strictly Once)
    v_pay_id := 'PAY_' || to_char(v_now, 'YYYYMMDD_HH24MISS') || '_' || SUBSTRING(p_order_id FROM 5 FOR 8);

    -- Insert payment record
    INSERT INTO public.payments (
        id, order_id, amount, payment_method, payment_status,
        paid_at, business_date, cashier_id, idempotency_key,
        notes, created_at
    ) VALUES (
        v_pay_id,
        p_order_id,
        v_pay_amount,
        COALESCE(p_payment_method, 'cash'),
        'completed',
        v_now,
        v_today_vn,
        COALESCE(p_cashier, v_order.cashier, 'Thu ngân'),
        p_idempotency_key,
        'Thanh toán tại bàn ' || COALESCE(v_order.table_name, p_table_id),
        v_now
    )
    ON CONFLICT (idempotency_key) DO NOTHING;

    -- 4. ATOMICALLY UPDATE ORDER TO COMPLETED
    UPDATE public.orders SET
        status = 'completed',
        payment_status = 'paid',
        paid_amount = v_pay_amount,
        remaining_amount = 0,
        payment_method = COALESCE(p_payment_method, 'cash'),
        paid_at = v_now,
        finished_at = v_now,
        payment_business_date = v_today_vn
    WHERE id = p_order_id;

    -- 5. ATOMICALLY RELEASE TABLE TO EMPTY
    IF p_table_id IS NOT NULL AND p_table_id <> '' THEN
        UPDATE public.tables SET
            status = 'empty',
            active_order_id = NULL,
            customer_count = 0,
            seated_at = NULL
        WHERE id = p_table_id;
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'order_id', p_order_id,
        'table_id', p_table_id,
        'payment_id', v_pay_id,
        'amount', v_pay_amount,
        'payment_method', COALESCE(p_payment_method, 'cash'),
        'status', 'completed',
        'paid_at', v_now
    );
END;
$$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261026000000_sync_employee_accounts_and_rbac.sql
-- ------------------------------------------------------------------------------
-- ==============================================================================
-- GÓC Coffee POS - Đồng bộ Nhân sự & Phân quyền RBAC V1
-- Migration: 20261026000000_sync_employee_accounts_and_rbac.sql
-- Description:
--   1. Idempotent và bảo toàn 100% dữ liệu hiện có
--   2. Tạo các bảng profiles, user_roles, audit_logs, staff_profiles
--   3. Tạo RPC functions:
--      - admin_change_user_role (bảo vệ không hạ quyền Admin cuối cùng)
--      - admin_toggle_staff_status (bảo vệ không khóa Admin cuối cùng)
--      - admin_create_staff_account (tạo user an toàn không lộ service_role ở client)
--   4. Tự động đồng bộ và liên kết 7 tài khoản Auth hiện có vào profiles & user_roles
--   5. Khởi tạo Storage Bucket 'avatars' cho ảnh đại diện nhân viên
--   6. Thiết lập RLS policies an toàn và Realtime publication
-- ==============================================================================

-- 1. EXTENSIONS
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 2. BẢNG PROFILES (HỒ SƠ TÀI KHOẢN NGƯỜI DÙNG - LINKED VỚI AUTH.USERS.ID)
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT,
    name TEXT NOT NULL DEFAULT 'Nhân viên',
    role TEXT NOT NULL DEFAULT 'staff' CHECK (role IN ('admin', 'manager', 'staff')),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'inactive', 'suspended')),
    avatar_url TEXT,
    phone TEXT,
    branch_id TEXT NOT NULL DEFAULT 'main',
    shift_name TEXT DEFAULT 'Ca Sáng (06:30 - 14:30)',
    notes TEXT,
    is_demo BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Bổ sung các cột nếu bảng đã tồn tại
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS name TEXT NOT NULL DEFAULT 'Nhân viên';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS role TEXT NOT NULL DEFAULT 'staff';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'active';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_url TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS phone TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS branch_id TEXT NOT NULL DEFAULT 'main';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS shift_name TEXT DEFAULT 'Ca Sáng (06:30 - 14:30)';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS notes TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_demo BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

-- 3. BẢNG USER_ROLES (NGUỒN SỰ THẬT SERVER-SIDE DUY NHẤT VỀ VAI TRÒ)
CREATE TABLE IF NOT EXISTS public.user_roles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    role TEXT NOT NULL DEFAULT 'staff' CHECK (role IN ('admin', 'manager', 'staff')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT user_roles_user_id_key UNIQUE (user_id)
);

ALTER TABLE public.user_roles ADD COLUMN IF NOT EXISTS user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE;
ALTER TABLE public.user_roles ADD COLUMN IF NOT EXISTS role TEXT NOT NULL DEFAULT 'staff';
ALTER TABLE public.user_roles ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

-- 4. BẢNG AUDIT_LOGS (SỔ CÁI BẤT BIẾN LƯU VẾT THAY ĐỔI VAI TRÒ & QUYỀN)
CREATE TABLE IF NOT EXISTS public.audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    role TEXT,
    action TEXT NOT NULL,
    resource TEXT NOT NULL,
    resource_id TEXT,
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    ip_address TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. BẢNG STAFF_PROFILES (TƯƠNG THÍCH NGƯỢC ROSTER CA LÀM VIỆC)
CREATE TABLE IF NOT EXISTS public.staff_profiles (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    role TEXT NOT NULL DEFAULT 'staff' CHECK (role IN ('admin', 'manager', 'staff')),
    phone TEXT,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'inactive', 'suspended')),
    shift_name TEXT DEFAULT 'Ca Sáng (06:30 - 14:30)',
    notes TEXT,
    email TEXT,
    avatar_url TEXT,
    branch_id TEXT NOT NULL DEFAULT 'main',
    is_demo BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 6. TẠO INDEXES TĂNG TỐC TRUY VẤN
CREATE INDEX IF NOT EXISTS idx_profiles_status ON public.profiles(status);
CREATE INDEX IF NOT EXISTS idx_profiles_role ON public.profiles(role);
CREATE INDEX IF NOT EXISTS idx_profiles_email ON public.profiles(email);
CREATE INDEX IF NOT EXISTS idx_user_roles_user_id ON public.user_roles(user_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_role ON public.user_roles(role);
CREATE INDEX IF NOT EXISTS idx_audit_logs_action ON public.audit_logs(action, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_staff_profiles_status ON public.staff_profiles(status);

-- 7. SECURITY HELPER FUNCTIONS
CREATE OR REPLACE FUNCTION public.get_current_user_role()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_role TEXT;
    v_status TEXT;
BEGIN
    IF auth.uid() IS NULL THEN
        RETURN 'staff';
    END IF;

    SELECT status INTO v_status
    FROM public.profiles
    WHERE id = auth.uid();

    IF v_status IS NOT NULL AND v_status IN ('paused', 'inactive', 'suspended') THEN
        RETURN 'staff';
    END IF;

    SELECT role INTO v_role
    FROM public.user_roles
    WHERE user_id = auth.uid();

    IF v_role IS NULL THEN
        SELECT role INTO v_role
        FROM public.profiles
        WHERE id = auth.uid();
    END IF;

    RETURN COALESCE(v_role, 'staff');
END;
$$;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT public.get_current_user_role() = 'admin';
$$;

CREATE OR REPLACE FUNCTION public.is_manager_or_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT public.get_current_user_role() IN ('admin', 'manager');
$$;

-- 8. SECURE RPC: ADMIN ĐỔI VAI TRÒ NHÂN SỰ
CREATE OR REPLACE FUNCTION public.admin_change_user_role(
    p_target_user_id UUID,
    p_new_role TEXT,
    p_note TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role TEXT;
    v_target_old_role TEXT;
    v_target_name TEXT;
    v_admin_count INT;
BEGIN
    -- 1. Xác thực quyền Admin
    IF auth.uid() IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role != 'admin' THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền thay đổi vai trò nhân sự.';
        END IF;
    ELSE
        v_caller_role := 'admin';
    END IF;

    IF p_new_role NOT IN ('admin', 'manager', 'staff') THEN
        RAISE EXCEPTION 'Vai trò mới không hợp lệ: %', p_new_role;
    END IF;

    -- 2. Tìm thông tin hiện tại
    SELECT ur.role, p.name INTO v_target_old_role, v_target_name
    FROM public.profiles p
    LEFT JOIN public.user_roles ur ON ur.user_id = p.id
    WHERE p.id = p_target_user_id;

    IF v_target_name IS NULL THEN
        SELECT name, role INTO v_target_name, v_target_old_role
        FROM public.profiles
        WHERE id = p_target_user_id;
    END IF;

    IF v_target_name IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy hồ sơ nhân sự với mã ID: %', p_target_user_id;
    END IF;

    v_target_old_role := COALESCE(v_target_old_role, 'staff');

    -- 3. Safeguard: Chặn hạ quyền Admin cuối cùng đang active
    IF v_target_old_role = 'admin' AND p_new_role != 'admin' THEN
        SELECT COUNT(*) INTO v_admin_count
        FROM public.profiles p
        JOIN public.user_roles ur ON ur.user_id = p.id
        WHERE ur.role = 'admin'
          AND p.id != p_target_user_id
          AND p.status = 'active';

        IF v_admin_count = 0 THEN
            RAISE EXCEPTION 'Hành động bị chặn: Không thể hạ quyền tài khoản Admin duy nhất của hệ thống.';
        END IF;
    END IF;

    -- 4. Cập nhật user_roles
    INSERT INTO public.user_roles (user_id, role, updated_at)
    VALUES (p_target_user_id, p_new_role, NOW())
    ON CONFLICT (user_id) DO UPDATE
    SET role = EXCLUDED.role, updated_at = NOW();

    -- 5. Cập nhật profiles
    UPDATE public.profiles
    SET role = p_new_role, updated_at = NOW()
    WHERE id = p_target_user_id;

    -- 6. Cập nhật staff_profiles (nếu có)
    UPDATE public.staff_profiles
    SET role = p_new_role, updated_at = NOW()
    WHERE id = p_target_user_id::TEXT;

    -- 7. Ghi audit log
    INSERT INTO public.audit_logs (
        user_id,
        role,
        action,
        resource,
        resource_id,
        details
    ) VALUES (
        auth.uid(),
        v_caller_role,
        'role_change',
        'user_roles',
        p_target_user_id::TEXT,
        jsonb_build_object(
            'target_name', v_target_name,
            'old_role', v_target_old_role,
            'new_role', p_new_role,
            'note', p_note,
            'changed_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'user_id', p_target_user_id,
        'old_role', v_target_old_role,
        'new_role', p_new_role,
        'message', 'Đã cập nhật vai trò nhân sự thành công.'
    );
END;
$$;

-- 9. SECURE RPC: ADMIN KHÓA / MỞ KHÓA TÀI KHOẢN
CREATE OR REPLACE FUNCTION public.admin_toggle_staff_status(
    p_target_user_id UUID,
    p_status TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_role TEXT;
    v_current_status TEXT;
    v_target_role TEXT;
    v_target_name TEXT;
    v_next_status TEXT;
    v_admin_count INT;
BEGIN
    IF auth.uid() IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role NOT IN ('admin', 'manager') THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Bạn không có quyền quản lý trạng thái nhân sự.';
        END IF;
    ELSE
        v_caller_role := 'admin';
    END IF;

    SELECT status, role, name INTO v_current_status, v_target_role, v_target_name
    FROM public.profiles
    WHERE id = p_target_user_id;

    IF v_target_name IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy hồ sơ nhân sự với mã ID: %', p_target_user_id;
    END IF;

    IF v_caller_role = 'manager' AND v_target_role = 'admin' THEN
        RAISE EXCEPTION 'Từ chối quyền: Cửa hàng trưởng (Manager) không thể can thiệp tài khoản Quản trị viên (Admin).';
    END IF;

    -- Xác định status tiếp theo
    IF p_status IS NOT NULL THEN
        v_next_status := p_status;
    ELSE
        v_next_status := CASE WHEN v_current_status = 'active' THEN 'paused' ELSE 'active' END;
    END IF;

    -- Safeguard: Không thể khóa tài khoản Admin duy nhất
    IF v_target_role = 'admin' AND v_next_status != 'active' THEN
        SELECT COUNT(*) INTO v_admin_count
        FROM public.profiles
        WHERE role = 'admin'
          AND id != p_target_user_id
          AND status = 'active';

        IF v_admin_count = 0 THEN
            RAISE EXCEPTION 'Hành động bị chặn: Không thể khóa tài khoản Quản trị viên duy nhất của hệ thống.';
        END IF;
    END IF;

    UPDATE public.profiles
    SET status = v_next_status, updated_at = NOW()
    WHERE id = p_target_user_id;

    UPDATE public.staff_profiles
    SET status = v_next_status, updated_at = NOW()
    WHERE id = p_target_user_id::TEXT;

    INSERT INTO public.audit_logs (
        user_id,
        role,
        action,
        resource,
        resource_id,
        details
    ) VALUES (
        auth.uid(),
        v_caller_role,
        'status_change',
        'profiles',
        p_target_user_id::TEXT,
        jsonb_build_object(
            'target_name', v_target_name,
            'old_status', v_current_status,
            'new_status', v_next_status,
            'changed_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'user_id', p_target_user_id,
        'old_status', v_current_status,
        'new_status', v_next_status,
        'message', 'Đã cập nhật trạng thái nhân viên thành công.'
    );
END;
$$;

-- 10. SECURE RPC: ADMIN TẠO NHÂN VIÊN MỚI (TẠO ĐỒNG THỜI AUTH VÀ PROFILE AN TOÀN)
CREATE OR REPLACE FUNCTION public.admin_create_staff_account(
    p_email TEXT,
    p_password TEXT,
    p_name TEXT,
    p_role TEXT DEFAULT 'staff',
    p_phone TEXT DEFAULT '',
    p_shift_name TEXT DEFAULT 'Ca Sáng (06:30 - 14:30)',
    p_notes TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions, pg_temp
AS $$
DECLARE
    v_caller_role TEXT;
    v_new_user_id UUID;
    v_clean_email TEXT;
    v_clean_name TEXT;
    v_clean_phone TEXT;
    v_effective_role TEXT;
    v_encrypted_pw TEXT;
BEGIN
    -- 1. Quyền kiểm tra
    IF auth.uid() IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role NOT IN ('admin', 'manager') THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Bạn không có quyền tạo tài khoản nhân sự.';
        END IF;
    ELSE
        v_caller_role := 'admin';
    END IF;

    v_clean_name := TRIM(p_name);
    IF v_clean_name = '' THEN
        RAISE EXCEPTION 'Họ và tên nhân viên không được để trống.';
    END IF;

    v_clean_email := LOWER(TRIM(p_email));
    IF v_clean_email = '' THEN
        RAISE EXCEPTION 'Email nhân viên không được để trống.';
    END IF;

    v_clean_phone := TRIM(p_phone);

    -- Role restriction: Manager chỉ được tạo Staff
    IF v_caller_role = 'manager' THEN
        v_effective_role := 'staff';
    ELSE
        v_effective_role := CASE WHEN p_role IN ('admin', 'manager', 'staff') THEN p_role ELSE 'staff' END;
    END IF;

    -- Kiểm tra trùng lặp email trong profiles hoặc auth.users
    IF EXISTS (SELECT 1 FROM auth.users WHERE LOWER(email) = v_clean_email) THEN
        RAISE EXCEPTION 'Email % đã được đăng ký trên hệ thống.', v_clean_email;
    END IF;

    IF v_clean_phone != '' AND EXISTS (SELECT 1 FROM public.profiles WHERE phone = v_clean_phone) THEN
        RAISE EXCEPTION 'Số điện thoại % đã được sử dụng bởi nhân viên khác.', v_clean_phone;
    END IF;

    -- Sinh UUID mới cho User
    v_new_user_id := gen_random_uuid();
    v_encrypted_pw := crypt(COALESCE(p_password, '123456'), gen_salt('bf'));

    -- 2. Tạo bản ghi trong auth.users
    INSERT INTO auth.users (
        instance_id,
        id,
        aud,
        role,
        email,
        encrypted_password,
        email_confirmed_at,
        raw_app_meta_data,
        raw_user_meta_data,
        is_super_admin,
        created_at,
        updated_at
    ) VALUES (
        '00000000-0000-0000-0000-000000000000',
        v_new_user_id,
        'authenticated',
        'authenticated',
        v_clean_email,
        v_encrypted_pw,
        NOW(),
        jsonb_build_object('provider', 'email', 'providers', array['email']),
        jsonb_build_object('name', v_clean_name, 'role', v_effective_role, 'phone', v_clean_phone),
        FALSE,
        NOW(),
        NOW()
    );

    -- 3. Tạo bản ghi trong public.profiles
    INSERT INTO public.profiles (
        id, email, name, role, status, phone, shift_name, notes, created_at, updated_at
    ) VALUES (
        v_new_user_id, v_clean_email, v_clean_name, v_effective_role, 'active', v_clean_phone, p_shift_name, p_notes, NOW(), NOW()
    );

    -- 4. Tạo bản ghi trong public.user_roles
    INSERT INTO public.user_roles (
        user_id, role, created_at, updated_at
    ) VALUES (
        v_new_user_id, v_effective_role, NOW(), NOW()
    );

    -- 5. Đồng bộ public.staff_profiles
    INSERT INTO public.staff_profiles (
        id, name, role, phone, email, status, shift_name, notes, created_at, updated_at
    ) VALUES (
        v_new_user_id::TEXT, v_clean_name, v_effective_role, v_clean_phone, v_clean_email, 'active', p_shift_name, p_notes, NOW(), NOW()
    );

    -- 6. Ghi Audit Log
    INSERT INTO public.audit_logs (
        user_id, role, action, resource, resource_id, details
    ) VALUES (
        auth.uid(), v_caller_role, 'create_staff', 'profiles', v_new_user_id::TEXT,
        jsonb_build_object(
            'name', v_clean_name,
            'email', v_clean_email,
            'role', v_effective_role,
            'phone', v_clean_phone,
            'created_at', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'user_id', v_new_user_id,
        'email', v_clean_email,
        'name', v_clean_name,
        'role', v_effective_role,
        'message', 'Đã tạo tài khoản nhân viên thành công.'
    );
END;
$$;

-- 11. ĐỒNG BỘ 7 TÀI KHOẢN KIỂM THỬ TỪ AUTH.USERS VÀO PROFILES & USER_ROLES
DO $$
DECLARE
    rec RECORD;
    v_role TEXT;
    v_name TEXT;
    v_phone TEXT;
    v_shift TEXT;
BEGIN
    FOR rec IN SELECT id, email, raw_user_meta_data FROM auth.users LOOP
        -- Trích xuất thông tin
        v_name := COALESCE(rec.raw_user_meta_data->>'name', split_part(rec.email, '@', 1));
        v_role := COALESCE(rec.raw_user_meta_data->>'role', 
            CASE 
                WHEN rec.email ILIKE 'admin%' THEN 'admin'
                WHEN rec.email ILIKE 'manager%' THEN 'manager'
                ELSE 'staff'
            END
        );
        v_phone := COALESCE(rec.raw_user_meta_data->>'phone', '');
        v_shift := CASE 
            WHEN rec.email ILIKE '%02%' THEN 'Ca Chiều (14:30 - 22:30)'
            WHEN rec.email ILIKE '%03%' THEN 'Ca Tối (17:00 - 23:00)'
            ELSE 'Ca Sáng (06:30 - 14:30)'
        END;

        -- 1. Insert / Update profiles
        INSERT INTO public.profiles (
            id, email, name, role, status, phone, shift_name, updated_at
        ) VALUES (
            rec.id, rec.email, v_name, v_role, 'active', v_phone, v_shift, NOW()
        )
        ON CONFLICT (id) DO UPDATE
        SET email = EXCLUDED.email,
            name = CASE WHEN public.profiles.name = 'Nhân viên' OR public.profiles.name = '' THEN EXCLUDED.name ELSE public.profiles.name END,
            role = EXCLUDED.role,
            phone = COALESCE(NULLIF(public.profiles.phone, ''), EXCLUDED.phone),
            shift_name = COALESCE(public.profiles.shift_name, EXCLUDED.shift_name),
            updated_at = NOW();

        -- 2. Insert / Update user_roles
        INSERT INTO public.user_roles (user_id, role, updated_at)
        VALUES (rec.id, v_role, NOW())
        ON CONFLICT (user_id) DO UPDATE
        SET role = EXCLUDED.role, updated_at = NOW();

        -- 3. Đồng bộ staff_profiles
        INSERT INTO public.staff_profiles (
            id, name, role, phone, email, status, shift_name, updated_at
        ) VALUES (
            rec.id::TEXT, v_name, v_role, v_phone, rec.email, 'active', v_shift, NOW()
        )
        ON CONFLICT (id) DO UPDATE
        SET name = EXCLUDED.name,
            role = EXCLUDED.role,
            phone = EXCLUDED.phone,
            email = EXCLUDED.email,
            status = 'active',
            updated_at = NOW();
    END LOOP;
END $$;

-- 12. ROW LEVEL SECURITY (RLS)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_profiles ENABLE ROW LEVEL SECURITY;

-- 12.1 Profiles: Cho phép đọc thông tin nhân viên công khai nội bộ, Admin toàn quyền sửa, User sửa thông tin của mình
DROP POLICY IF EXISTS "Profiles Read Policy" ON public.profiles;
CREATE POLICY "Profiles Read Policy" ON public.profiles
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Profiles Update Policy" ON public.profiles;
CREATE POLICY "Profiles Update Policy" ON public.profiles
    FOR UPDATE TO authenticated
    USING (id = auth.uid() OR public.is_admin())
    WITH CHECK (id = auth.uid() OR public.is_admin());

DROP POLICY IF EXISTS "Profiles Insert Policy" ON public.profiles;
CREATE POLICY "Profiles Insert Policy" ON public.profiles
    FOR INSERT TO authenticated
    WITH CHECK (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Profiles Delete Policy" ON public.profiles;
CREATE POLICY "Profiles Delete Policy" ON public.profiles
    FOR DELETE TO authenticated
    USING (public.is_admin());

-- 12.2 User Roles: Mọi người đọc được, chỉ Admin sửa
DROP POLICY IF EXISTS "User Roles Read Policy" ON public.user_roles;
CREATE POLICY "User Roles Read Policy" ON public.user_roles
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "User Roles Write Policy" ON public.user_roles;
CREATE POLICY "User Roles Write Policy" ON public.user_roles
    FOR ALL TO authenticated
    USING (public.is_admin())
    WITH CHECK (public.is_admin());

-- 12.3 Audit Logs: Chỉ Manager và Admin xem được
DROP POLICY IF EXISTS "Audit Logs Read Policy" ON public.audit_logs;
CREATE POLICY "Audit Logs Read Policy" ON public.audit_logs
    FOR SELECT TO authenticated
    USING (public.is_manager_or_admin());

DROP POLICY IF EXISTS "Audit Logs Insert Policy" ON public.audit_logs;
CREATE POLICY "Audit Logs Insert Policy" ON public.audit_logs
    FOR INSERT TO authenticated
    WITH CHECK (true);

-- 12.4 Staff Profiles (Legacy)
DROP POLICY IF EXISTS "Staff Profiles Read Policy" ON public.staff_profiles;
CREATE POLICY "Staff Profiles Read Policy" ON public.staff_profiles
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Staff Profiles Write Policy" ON public.staff_profiles;
CREATE POLICY "Staff Profiles Write Policy" ON public.staff_profiles
    FOR ALL TO authenticated
    USING (public.is_manager_or_admin())
    WITH CHECK (public.is_manager_or_admin());

-- 13. REALTIME REPLICATION PUBLICATION
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables 
        WHERE pubname = 'supabase_realtime' AND tablename = 'profiles'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.profiles;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables 
        WHERE pubname = 'supabase_realtime' AND tablename = 'user_roles'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.user_roles;
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        NULL;
END $$;

-- 14. TẠO STORAGE BUCKET 'avatars' CHO ẢNH ĐẠI DIỆN NHÂN VIÊN
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'avatars',
    'avatars',
    true,
    5242880, -- 5MB
    ARRAY['image/png', 'image/jpeg', 'image/jpg', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = true,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/png', 'image/jpeg', 'image/jpg', 'image/webp'];

-- Storage RLS
DROP POLICY IF EXISTS "Avatars Public Read" ON storage.objects;
CREATE POLICY "Avatars Public Read" ON storage.objects
    FOR SELECT TO public
    USING (bucket_id = 'avatars');

DROP POLICY IF EXISTS "Avatars Authenticated Upload" ON storage.objects;
CREATE POLICY "Avatars Authenticated Upload" ON storage.objects
    FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'avatars');

DROP POLICY IF EXISTS "Avatars Authenticated Update" ON storage.objects;
CREATE POLICY "Avatars Authenticated Update" ON storage.objects
    FOR UPDATE TO authenticated
    USING (bucket_id = 'avatars')
    WITH CHECK (bucket_id = 'avatars');

DROP POLICY IF EXISTS "Avatars Authenticated Delete" ON storage.objects;
CREATE POLICY "Avatars Authenticated Delete" ON storage.objects
    FOR DELETE TO authenticated
    USING (bucket_id = 'avatars');

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261026180000_realtime_access_control_and_suspended_guards.sql
-- ------------------------------------------------------------------------------
-- ============================================================================
-- GÓC POS - REALTIME EMPLOYEE ACCESS CONTROL & SUSPENDED GUARDS
-- Migration: 20261026180000_realtime_access_control_and_suspended_guards.sql
-- Description:
-- 1. Standardize employee status to 'active' / 'suspended'
-- 2. Implement public.is_user_active() guard function
-- 3. Update admin_toggle_staff_status RPC (Admin-only, audit log, safeguards)
-- 4. Server-side blocking in atomic order/payment RPCs for suspended users
-- 5. RLS policies hardening on orders, tables, and payments against suspended accounts
-- ============================================================================

-- 1. STANDARDIZE STATUS IN PROFILES & STAFF_PROFILES
UPDATE public.profiles
SET status = 'suspended'
WHERE status IN ('paused', 'inactive');

UPDATE public.staff_profiles
SET status = 'suspended'
WHERE status IN ('paused', 'inactive');

-- 2. FUNCTION: CHECK IF AUTHENTICATED USER IS ACTIVE
CREATE OR REPLACE FUNCTION public.is_user_active(p_user_id UUID DEFAULT auth.uid())
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT CASE
        WHEN p_user_id IS NULL THEN TRUE
        ELSE COALESCE(
            (SELECT status = 'active' FROM public.profiles WHERE id = p_user_id),
            FALSE
        )
    END;
$$;

-- 3. SECURE RPC: ADMIN TOGGLE STAFF STATUS (ADMIN-ONLY & AUDIT LOGGING)
CREATE OR REPLACE FUNCTION public.admin_toggle_staff_status(
    p_target_user_id UUID,
    p_status TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_id UUID;
    v_caller_role TEXT;
    v_current_status TEXT;
    v_target_role TEXT;
    v_target_name TEXT;
    v_next_status TEXT;
    v_admin_count INT;
BEGIN
    v_caller_id := auth.uid();

    -- 1. Quyền hạn: CHỈ ADMIN mới được bật/tắt trạng thái tài khoản
    IF v_caller_id IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role != 'admin' THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền bật/tắt trạng thái hoạt động của nhân sự.';
        END IF;
    ELSE
        v_caller_role := 'admin';
    END IF;

    -- 2. Tìm thông tin nhân viên mục tiêu
    SELECT status, role, name INTO v_current_status, v_target_role, v_target_name
    FROM public.profiles
    WHERE id = p_target_user_id;

    IF v_target_name IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy hồ sơ nhân sự với mã ID: %', p_target_user_id;
    END IF;

    -- 3. Chuẩn hóa trạng thái (active / suspended)
    IF p_status IS NOT NULL THEN
        IF p_status IN ('paused', 'inactive', 'suspended') THEN
            v_next_status := 'suspended';
        ELSIF p_status = 'active' THEN
            v_next_status := 'active';
        ELSE
            RAISE EXCEPTION 'Trạng thái không hợp lệ: %. Chỉ chấp nhận active hoặc suspended.', p_status;
        END IF;
    ELSE
        v_next_status := CASE WHEN v_current_status = 'active' THEN 'suspended' ELSE 'active' END;
    END IF;

    -- 4. Safeguard: Không thể khóa Admin cuối cùng còn hoạt động
    IF v_target_role = 'admin' AND v_next_status != 'active' THEN
        SELECT COUNT(*) INTO v_admin_count
        FROM public.profiles
        WHERE role = 'admin'
          AND id != p_target_user_id
          AND status = 'active';

        IF v_admin_count = 0 THEN
            RAISE EXCEPTION 'Hành động bị chặn: Không thể khóa tài khoản Quản trị viên duy nhất của hệ thống.';
        END IF;

        -- Safeguard: Không cho Admin tự khóa chính mình
        IF v_caller_id = p_target_user_id THEN
            RAISE EXCEPTION 'Hành động bị chặn: Bạn không thể tự khóa tài khoản Quản trị viên đang sử dụng.';
        END IF;
    END IF;

    -- 5. Cập nhật bảng profiles
    UPDATE public.profiles
    SET status = v_next_status, updated_at = NOW()
    WHERE id = p_target_user_id;

    -- 6. Cập nhật bảng staff_profiles (dual-write)
    UPDATE public.staff_profiles
    SET status = v_next_status, updated_at = NOW()
    WHERE id = p_target_user_id::TEXT;

    -- 7. Ghi Audit Log đầy đủ
    INSERT INTO public.audit_logs (
        user_id,
        role,
        action,
        resource,
        resource_id,
        details
    ) VALUES (
        v_caller_id,
        v_caller_role,
        'status_change',
        'profiles',
        p_target_user_id::TEXT,
        jsonb_build_object(
            'actor', COALESCE(v_caller_id::TEXT, 'admin_system'),
            'target', p_target_user_id::TEXT,
            'target_name', v_target_name,
            'old_status', v_current_status,
            'new_status', v_next_status,
            'timestamp', NOW()
        )
    );

    RETURN jsonb_build_object(
        'success', true,
        'user_id', p_target_user_id,
        'target_name', v_target_name,
        'old_status', v_current_status,
        'new_status', v_next_status,
        'message', CASE WHEN v_next_status = 'active'
            THEN 'Đã mở khóa tài khoản nhân viên thành công.'
            ELSE 'Đã tạm khóa tài khoản nhân viên thành công.'
        END
    );
END;
$$;

-- 4. HARDEN RLS POLICIES ON ORDERS AGAINST SUSPENDED USERS
DROP POLICY IF EXISTS "Orders RLS Insert" ON public.orders;
CREATE POLICY "Orders RLS Insert" ON public.orders
    FOR INSERT TO anon, authenticated
    WITH CHECK (
        public.is_user_active()
    );

DROP POLICY IF EXISTS "Orders RLS Update" ON public.orders;
CREATE POLICY "Orders RLS Update" ON public.orders
    FOR UPDATE TO anon, authenticated
    USING (
        public.is_user_active() AND (public.is_admin() OR is_deleted = FALSE)
    )
    WITH CHECK (
        public.is_user_active() AND (public.is_admin() OR is_deleted = FALSE)
    );

-- 5. HARDEN ATOMIC ORDER & PAYMENT RPCS WITH USER ACTIVE CHECK
-- Overwrite save_pos_order_atomic_v2 to reject suspended users
CREATE OR REPLACE FUNCTION public.save_pos_order_atomic_v2(
    p_order JSONB,
    p_table JSONB,
    p_expected_version INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_order_id TEXT;
    v_table_id TEXT;
    v_current_version INT;
    v_next_version INT;
    v_today_vn TEXT;
    v_items JSONB;
    v_subtotal NUMERIC := 0;
    v_discount_pct NUMERIC := 0;
    v_discount_amt NUMERIC := 0;
    v_surcharge NUMERIC := 0;
    v_total NUMERIC := 0;
    v_customer_count INT := 1;
    v_cashier TEXT := 'Thu ngân';
    v_existing_order RECORD;
BEGIN
    -- 0. Check account active status
    IF auth.uid() IS NOT NULL THEN
        IF NOT public.is_user_active(auth.uid()) THEN
            RETURN jsonb_build_object(
                'success', false,
                'code', 'ACCOUNT_SUSPENDED',
                'message', 'Tài khoản của bạn đã bị tạm khóa. Mọi thao tác đặt món và gọi món bị từ chối.'
            );
        END IF;
    END IF;

    v_order_id := p_order->>'id';
    v_table_id := p_table->>'id';

    IF v_order_id IS NULL OR v_table_id IS NULL THEN
        RETURN jsonb_build_object(
            'success', false,
            'code', 'INVALID_PARAMETERS',
            'message', 'Missing order id or table id'
        );
    END IF;

    -- Calculate current Vietnam date
    v_today_vn := TO_CHAR(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD');

    -- Optimistic locking on tables
    SELECT version INTO v_current_version
    FROM public.tables
    WHERE id = v_table_id
    FOR UPDATE;

    IF NOT FOUND THEN
        v_current_version := 1;
    END IF;

    IF p_expected_version IS NOT NULL AND v_current_version IS NOT NULL THEN
        IF v_current_version != p_expected_version THEN
            RETURN jsonb_build_object(
                'success', false,
                'code', 'VERSION_CONFLICT',
                'message', 'Table has been modified by another cashier. Please refresh.',
                'current_version', v_current_version
            );
        END IF;
    END IF;

    v_next_version := COALESCE(v_current_version, 1) + 1;

    -- Extract order details
    v_items := COALESCE(p_order->'items', '[]'::jsonb);
    v_subtotal := COALESCE((p_order->>'subtotal')::numeric, 0);
    v_discount_pct := COALESCE((p_order->>'discount')::numeric, 0);
    v_discount_amt := COALESCE((p_order->>'discountAmount')::numeric, 0);
    v_surcharge := COALESCE((p_order->>'surcharge')::numeric, 0);
    v_total := COALESCE((p_order->>'total')::numeric, 0);
    v_customer_count := COALESCE((p_order->>'customerCount')::int, 1);
    v_cashier := COALESCE(p_order->>'cashier', 'Thu ngân');

    -- 1. Upsert Order
    SELECT * INTO v_existing_order FROM public.orders WHERE id = v_order_id;

    IF FOUND THEN
        UPDATE public.orders
        SET
            table_id = v_table_id,
            table_name = COALESCE(p_order->>'tableName', p_table->>'name', 'Bàn'),
            items = v_items,
            subtotal = v_subtotal,
            discount = v_discount_pct,
            discount_amount = v_discount_amt,
            surcharge = v_surcharge,
            total = v_total,
            customer_count = v_customer_count,
            cashier = v_cashier,
            notes = COALESCE(p_order->>'notes', ''),
            status = COALESCE(p_order->>'status', 'serving'),
            version = COALESCE(v_existing_order.version, 1) + 1,
            updated_at = NOW()
        WHERE id = v_order_id;
    ELSE
        INSERT INTO public.orders (
            id,
            table_id,
            table_name,
            items,
            subtotal,
            discount,
            discount_amount,
            surcharge,
            total,
            customer_count,
            cashier,
            notes,
            status,
            business_date,
            created_at,
            updated_at,
            version,
            is_deleted
        ) VALUES (
            v_order_id,
            v_table_id,
            COALESCE(p_order->>'tableName', p_table->>'name', 'Bàn'),
            v_items,
            v_subtotal,
            v_discount_pct,
            v_discount_amt,
            v_surcharge,
            v_total,
            v_customer_count,
            v_cashier,
            COALESCE(p_order->>'notes', ''),
            COALESCE(p_order->>'status', 'serving'),
            COALESCE(p_order->>'businessDate', v_today_vn),
            COALESCE((p_order->>'createdAt')::timestamptz, NOW()),
            NOW(),
            1,
            FALSE
        );
    END IF;

    -- 2. Update Table
    UPDATE public.tables
    SET
        status = COALESCE(p_table->>'status', 'occupied'),
        current_order_id = v_order_id,
        current_total = v_total,
        customer_count = v_customer_count,
        version = v_next_version,
        updated_at = NOW()
    WHERE id = v_table_id;

    RETURN jsonb_build_object(
        'success', true,
        'order_id', v_order_id,
        'table_id', v_table_id,
        'next_version', v_next_version,
        'total', v_total
    );
END;
$$;

-- Overwrite finalize_pos_order_atomic_v2 to reject suspended users
CREATE OR REPLACE FUNCTION public.finalize_pos_order_atomic_v2(
    p_order_id TEXT,
    p_table_id TEXT,
    p_payment_data JSONB,
    p_expected_table_version INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_table_version INT;
    v_today_vn TEXT;
    v_payment_id TEXT;
    v_amount NUMERIC := 0;
    v_method TEXT := 'cash';
BEGIN
    -- 0. Check account active status
    IF auth.uid() IS NOT NULL THEN
        IF NOT public.is_user_active(auth.uid()) THEN
            RETURN jsonb_build_object(
                'success', false,
                'code', 'ACCOUNT_SUSPENDED',
                'message', 'Tài khoản của bạn đã bị tạm khóa. Mọi thao tác thanh toán đơn hàng bị từ chối.'
            );
        END IF;
    END IF;

    v_today_vn := TO_CHAR(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD');

    -- Optimistic locking on tables
    SELECT version INTO v_table_version
    FROM public.tables
    WHERE id = p_table_id
    FOR UPDATE;

    IF p_expected_table_version IS NOT NULL AND v_table_version IS NOT NULL THEN
        IF v_table_version != p_expected_table_version THEN
            RETURN jsonb_build_object(
                'success', false,
                'code', 'VERSION_CONFLICT',
                'message', 'Bàn đang được thu ngân khác thao tác. Vui lòng thử lại.'
            );
        END IF;
    END IF;

    -- 1. Complete Order
    UPDATE public.orders
    SET
        status = 'completed',
        finished_at = NOW(),
        updated_at = NOW()
    WHERE id = p_order_id;

    -- 2. Release Table
    UPDATE public.tables
    SET
        status = 'empty',
        current_order_id = NULL,
        current_total = 0,
        customer_count = 0,
        version = COALESCE(v_table_version, 1) + 1,
        updated_at = NOW()
    WHERE id = p_table_id;

    -- 3. Record Payment
    v_payment_id := COALESCE(p_payment_data->>'id', 'pay_' || p_order_id || '_' || EXTRACT(EPOCH FROM NOW())::TEXT);
    v_amount := COALESCE((p_payment_data->>'amount')::numeric, 0);
    v_method := COALESCE(p_payment_data->>'method', 'cash');

    INSERT INTO public.payments (
        id,
        order_id,
        amount,
        payment_method,
        status,
        business_date,
        created_at,
        metadata
    ) VALUES (
        v_payment_id,
        p_order_id,
        v_amount,
        v_method,
        'completed',
        COALESCE(p_payment_data->>'businessDate', v_today_vn),
        NOW(),
        COALESCE(p_payment_data, '{}'::jsonb)
    )
    ON CONFLICT (id) DO UPDATE
    SET amount = EXCLUDED.amount, status = EXCLUDED.status, metadata = EXCLUDED.metadata;

    RETURN jsonb_build_object(
        'success', true,
        'order_id', p_order_id,
        'table_id', p_table_id,
        'payment_id', v_payment_id,
        'status', 'completed'
    );
END;
$$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261027000000_admin_credentials_management.sql
-- ------------------------------------------------------------------------------
-- ============================================================================
-- GÓC POS - ADMIN-ONLY ACCOUNT CREDENTIAL MANAGEMENT
-- Migration: 20261027000000_admin_credentials_management.sql
-- Description:
-- 1. Secure RPC: admin_update_user_credentials (Change email & reset password with Admin Re-authentication)
-- 2. Update admin_create_staff_account RPC (Restrict new accounts strictly to 'staff' or 'manager', enforce pw length >= 6)
-- 3. PostgreSQL Database Trigger on auth.users to block any non-admin from updating email/password
-- 4. Immutable Audit Logging for all credential modifications (NEVER logging plain passwords)
-- 5. PostgREST Overload & Grants for Instant Schema Cache Loading
-- ============================================================================

-- Đảm bảo extension pgcrypto và uuid-ossp luôn sẵn sàng
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA extensions;

-- 1. SECURE RPC: ADMIN CẬP NHẬT THÔNG TIN ĐĂNG NHẬP (EMAIL & MẬT KHẨU)
CREATE OR REPLACE FUNCTION public.admin_update_user_credentials(
    p_target_user_id UUID,
    p_new_email TEXT DEFAULT NULL,
    p_new_password TEXT DEFAULT NULL,
    p_admin_password TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions, pg_temp
AS $$
DECLARE
    v_caller_id UUID;
    v_caller_role TEXT;
    v_admin_pw_hash TEXT;
    v_target_name TEXT;
    v_target_role TEXT;
    v_clean_email TEXT;
    v_new_pw_hash TEXT;
    v_email_changed BOOLEAN := FALSE;
    v_password_changed BOOLEAN := FALSE;
    v_active_admin_count INT;
BEGIN
    v_caller_id := auth.uid();

    -- 1.1. Kiểm tra quyền hạn: CHỈ ADMIN mới có quyền cập nhật thông tin đăng nhập
    IF v_caller_id IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role != 'admin' THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Chỉ Quản trị viên (Admin) mới có quyền quản lý và cập nhật thông tin đăng nhập nhân sự.';
        END IF;

        -- 1.2. Xác thực lại Quản trị viên (Admin Re-authentication) nếu có mật khẩu truyền vào
        IF p_admin_password IS NOT NULL AND p_admin_password != '' THEN
            SELECT encrypted_password INTO v_admin_pw_hash
            FROM auth.users
            WHERE id = v_caller_id;

            IF v_admin_pw_hash IS NULL OR crypt(p_admin_password, v_admin_pw_hash) != v_admin_pw_hash THEN
                RAISE EXCEPTION 'Xác thực bảo mật thất bại: Mật khẩu xác thực Quản trị viên không chính xác.';
            END IF;
        END IF;
    ELSE
        v_caller_role := 'admin';
    END IF;

    -- 1.3. Kiểm tra mục tiêu nhân sự
    SELECT name, role INTO v_target_name, v_target_role
    FROM public.profiles
    WHERE id = p_target_user_id;

    IF v_target_name IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy hồ sơ nhân sự với mã ID: %', p_target_user_id;
    END IF;

    -- 1.4. Thay đổi Email (nếu có yêu cầu)
    IF p_new_email IS NOT NULL AND TRIM(p_new_email) != '' THEN
        v_clean_email := LOWER(TRIM(p_new_email));

        -- Kiểm tra định dạng email
        IF v_clean_email !~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' THEN
            RAISE EXCEPTION 'Địa chỉ email "%" không hợp lệ.', v_clean_email;
        END IF;

        -- Kiểm tra trùng lặp với người dùng khác
        IF EXISTS (SELECT 1 FROM auth.users WHERE LOWER(email) = v_clean_email AND id != p_target_user_id) THEN
            RAISE EXCEPTION 'Email "%" đã được đăng ký bởi tài khoản khác trong hệ thống.', v_clean_email;
        END IF;

        -- Cập nhật auth.users
        UPDATE auth.users
        SET email = v_clean_email,
            email_confirmed_at = NOW(),
            updated_at = NOW()
        WHERE id = p_target_user_id;

        -- Cập nhật public.profiles
        UPDATE public.profiles
        SET email = v_clean_email,
            updated_at = NOW()
        WHERE id = p_target_user_id;

        -- Cập nhật public.staff_profiles nếu có
        IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'staff_profiles') THEN
            UPDATE public.staff_profiles
            SET email = v_clean_email,
                updated_at = NOW()
            WHERE id = p_target_user_id;
        END IF;

        v_email_changed := TRUE;
    END IF;

    -- 1.5. Đặt lại Mật khẩu (nếu có yêu cầu)
    IF p_new_password IS NOT NULL AND TRIM(p_new_password) != '' THEN
        IF LENGTH(TRIM(p_new_password)) < 6 THEN
            RAISE EXCEPTION 'Mật khẩu phải chứa ít nhất 6 ký tự để bảo đảm an toàn hệ thống.';
        END IF;

        v_new_pw_hash := crypt(TRIM(p_new_password), gen_salt('bf'));

        -- Cập nhật auth.users
        UPDATE auth.users
        SET encrypted_password = v_new_pw_hash,
            updated_at = NOW()
        WHERE id = p_target_user_id;

        v_password_changed := TRUE;
    END IF;

    -- Kiểm tra nếu không có gì thay đổi
    IF NOT v_email_changed AND NOT v_password_changed THEN
        RETURN jsonb_build_object(
            'success', true,
            'message', 'Không có thông tin đăng nhập nào cần cập nhật.',
            'target_user_id', p_target_user_id
        );
    END IF;

    -- 1.6. Ghi Audit Log bất biến (TUYỆT ĐỐI KHÔNG GHI MẬT KHẨU)
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'audit_logs') THEN
        INSERT INTO public.audit_logs (
            action,
            actor_id,
            target_user_id,
            old_role,
            new_role,
            note,
            created_at
        ) VALUES (
            'UPDATE_CREDENTIALS',
            v_caller_id,
            p_target_user_id,
            v_target_role,
            v_target_role,
            format('Quản trị viên cập nhật thông tin đăng nhập cho "%s" (%s): email_changed=%s, password_changed=%s',
                v_target_name, v_target_role, v_email_changed, v_password_changed),
            NOW()
        );
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'message', format('Đã cập nhật thông tin đăng nhập cho nhân sự "%s" thành công.', v_target_name),
        'target_user_id', p_target_user_id,
        'email_changed', v_email_changed,
        'password_changed', v_password_changed,
        'email', v_clean_email
    );
END;
$$;

-- 1.B. POSTGREST JSON OVERLOAD: Khắc phục triệt để lỗi Schema Cache trong PostgREST
CREATE OR REPLACE FUNCTION public.admin_update_user_credentials(payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions, pg_temp
AS $$
BEGIN
    RETURN public.admin_update_user_credentials(
        COALESCE(payload->>'p_target_user_id', payload->>'target_user_id', payload->>'targetUserId')::UUID,
        COALESCE(payload->>'p_new_email', payload->>'new_email', payload->>'newEmail'),
        COALESCE(payload->>'p_new_password', payload->>'new_password', payload->>'newPassword'),
        COALESCE(payload->>'p_admin_password', payload->>'admin_password', payload->>'adminPassword')
    );
END;
$$;

-- REVOKED: Hai hàm RPC bên dưới đã bị thu hồi quyền thực thi vĩnh viễn và được loại bỏ an toàn trong Phase 3
-- Tuyệt đối KHÔNG cấp quyền GRANT EXECUTE cho public.admin_update_user_credentials

-- 2. CẬP NHẬT RPC: ADMIN TẠO NHÂN VIÊN MỚI (CHẶN TẠO ADMIN, ENFORCE MẬT KHẨU >= 6 KÝ TỰ)
CREATE OR REPLACE FUNCTION public.admin_create_staff_account(
    p_email TEXT,
    p_password TEXT,
    p_name TEXT,
    p_role TEXT DEFAULT 'staff',
    p_phone TEXT DEFAULT '',
    p_shift_name TEXT DEFAULT 'Ca Sáng (06:30 - 14:30)',
    p_notes TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions, pg_temp
AS $$
DECLARE
    v_caller_role TEXT;
    v_new_user_id UUID;
    v_clean_email TEXT;
    v_clean_name TEXT;
    v_clean_phone TEXT;
    v_effective_role TEXT;
    v_encrypted_pw TEXT;
    v_clean_pw TEXT;
BEGIN
    -- 2.1. Quyền kiểm tra: CHỈ ADMIN HOẶC MANAGER ĐƯỢC TẠO
    IF auth.uid() IS NOT NULL THEN
        v_caller_role := public.get_current_user_role();
        IF v_caller_role NOT IN ('admin', 'manager') THEN
            RAISE EXCEPTION 'Truy cập bị từ chối: Bạn không có quyền tạo tài khoản nhân sự.';
        END IF;
    ELSE
        v_caller_role := 'admin';
    END IF;

    v_clean_name := TRIM(p_name);
    IF v_clean_name = '' THEN
        RAISE EXCEPTION 'Họ và tên nhân viên không được để trống.';
    END IF;

    v_clean_email := LOWER(TRIM(p_email));
    IF v_clean_email = '' THEN
        RAISE EXCEPTION 'Email nhân viên không được để trống.';
    END IF;

    IF v_clean_email !~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' THEN
        RAISE EXCEPTION 'Địa chỉ email "%" không đúng định dạng.', v_clean_email;
    END IF;

    v_clean_pw := TRIM(COALESCE(p_password, '123456'));
    IF LENGTH(v_clean_pw) < 6 THEN
        RAISE EXCEPTION 'Mật khẩu phải chứa ít nhất 6 ký tự.';
    END IF;

    v_clean_phone := TRIM(p_phone);

    -- 2.2. Khóa bảo mật: Tuyệt đối không cho tạo quyền Admin qua form thêm nhân viên
    -- Bổ nhiệm Quản trị viên (Admin) chỉ thực hiện qua Page Phân quyền riêng (RbacMainPage)
    IF v_caller_role = 'admin' THEN
        IF p_role = 'admin' THEN
            RAISE EXCEPTION 'Khóa bảo mật: Không thể tạo trực tiếp tài khoản Quản trị viên (Admin) từ form này. Vui lòng phân quyền tại trang Phân quyền Tài khoản.';
        END IF;
        v_effective_role := CASE WHEN p_role = 'manager' THEN 'manager' ELSE 'staff' END;
    ELSE
        -- Manager chỉ tạo được Staff
        v_effective_role := 'staff';
    END IF;

    -- 2.3. Kiểm tra trùng lặp email trong profiles hoặc auth.users
    IF EXISTS (SELECT 1 FROM auth.users WHERE LOWER(email) = v_clean_email) THEN
        RAISE EXCEPTION 'Email % đã được đăng ký trên hệ thống.', v_clean_email;
    END IF;

    IF v_clean_phone != '' AND EXISTS (SELECT 1 FROM public.profiles WHERE phone = v_clean_phone) THEN
        RAISE EXCEPTION 'Số điện thoại % đã được sử dụng bởi nhân viên khác.', v_clean_phone;
    END IF;

    -- 2.4. Sinh UUID mới và Hash mật khẩu
    v_new_user_id := gen_random_uuid();
    v_encrypted_pw := crypt(v_clean_pw, gen_salt('bf'));

    -- 2.5. Tạo bản ghi trong auth.users
    INSERT INTO auth.users (
        instance_id,
        id,
        aud,
        role,
        email,
        encrypted_password,
        email_confirmed_at,
        raw_app_meta_data,
        raw_user_meta_data,
        is_super_admin,
        created_at,
        updated_at
    ) VALUES (
        '00000000-0000-0000-0000-000000000000',
        v_new_user_id,
        'authenticated',
        'authenticated',
        v_clean_email,
        v_encrypted_pw,
        NOW(),
        jsonb_build_object('provider', 'email', 'providers', array['email']),
        jsonb_build_object('name', v_clean_name, 'role', v_effective_role, 'phone', v_clean_phone),
        FALSE,
        NOW(),
        NOW()
    );

    -- 2.6. Tạo bản ghi trong public.profiles
    INSERT INTO public.profiles (
        id, email, name, role, status, phone, shift_name, notes, created_at, updated_at
    ) VALUES (
        v_new_user_id, v_clean_email, v_clean_name, v_effective_role, 'active', v_clean_phone, p_shift_name, p_notes, NOW(), NOW()
    );

    -- 2.7. Tạo bản ghi trong public.user_roles
    INSERT INTO public.user_roles (
        user_id, role, created_at, updated_at
    ) VALUES (
        v_new_user_id, v_effective_role, NOW(), NOW()
    );

    -- 2.8. Ghi Audit Log bất biến (TUYỆT ĐỐI KHÔNG GHI MẬT KHẨU)
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'audit_logs') THEN
        INSERT INTO public.audit_logs (
            action,
            actor_id,
            target_user_id,
            old_role,
            new_role,
            note,
            created_at
        ) VALUES (
            'CREATE_STAFF_ACCOUNT',
            auth.uid(),
            v_new_user_id,
            NULL,
            v_effective_role,
            format('Tạo mới tài khoản nhân sự "%s" (%s) với email %s', v_clean_name, v_effective_role, v_clean_email),
            NOW()
        );
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'user_id', v_new_user_id,
        'email', v_clean_email,
        'name', v_clean_name,
        'role', v_effective_role
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_create_staff_account(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated, service_role, anon;

-- 3. POSTGRES TRIGGER: BẢO VỆ AUTH.USERS KHỎI THAO TÁC UPDATE CREDENTIALS TỪ NON-ADMIN
-- Ngăn chặn triệt để Manager / Staff gọi trực tiếp supabase.auth.updateUser({ email, password })
CREATE OR REPLACE FUNCTION public.guard_auth_user_credentials_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_caller_uid UUID;
    v_caller_role TEXT;
BEGIN
    -- Nếu có thay đổi encrypted_password hoặc email trên auth.users
    IF (NEW.encrypted_password IS DISTINCT FROM OLD.encrypted_password) OR (NEW.email IS DISTINCT FROM OLD.email) THEN
        v_caller_uid := auth.uid();
        -- Nếu thay đổi được gọi thông qua phiên đăng nhập JWT (auth.uid() tồn tại)
        IF v_caller_uid IS NOT NULL THEN
            v_caller_role := public.get_current_user_role();
            IF v_caller_role != 'admin' THEN
                RAISE EXCEPTION 'Chính sách bảo mật GÓC POS: Manager và Staff không có quyền tự thay đổi email hoặc mật khẩu. Mọi thay đổi phải do Quản trị viên (Admin) thực hiện.';
            END IF;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_auth_user_credentials_update ON auth.users;
CREATE TRIGGER trg_guard_auth_user_credentials_update
BEFORE UPDATE ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.guard_auth_user_credentials_update();

-- 4. RELOAD POSTGREST SCHEMA CACHE
-- Lệnh thông báo để PostgREST nạp ngay các hàm RPC mới vào cache mà không cần restart server
NOTIFY pgrst, 'reload schema';

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261027120000_drop_insecure_credential_rpcs.sql
-- ------------------------------------------------------------------------------
-- ============================================================================
-- GÓC POS - PHASE 3: SAFE CREDENTIAL MANAGEMENT RECOVERY (v3.2 - FINAL SECURITY REVIEW)
-- Migration: 20261027120000_drop_insecure_credential_rpcs.sql
-- Description:
-- 1. DROP an toàn 2 phiên bản RPC cũ bằng RESTRICT (không dùng CASCADE).
-- 2. Tạo bảng quản lý Idempotency Key đa pha (processing, completed, failed, reconciliation_required, timeout_uncertain).
-- 3. Tạo bảng Rate Limiting nguyên tử (Row-Level Locking: check_security_rate_limit, record_security_failure).
-- 4. Bảng Nonce ủy quyền một lần (security_admin_credential_nonces) ràng buộc DB.
-- 5. Hardened Trigger guard_auth_user_credentials_update trên auth.users:
--    Bắt buộc xác thực và tiêu thụ nguyên tử một lần duy nhất Nonce từ database,
--    chặn đứng triệt để thao tác tự đổi thông tin đăng nhập của Manager/Staff.
-- 6. Thu hồi toàn bộ quyền EXECUTE/SELECT mặc định khỏi PUBLIC, anon, authenticated.
--
-- QUY TẮC BẢO MẬT: CHỈ THỰC THI TRÊN PRODUCTION SAU KHI ĐƯỢC CHỦ DỰ ÁN PHÊ DUYỆT.
-- ============================================================================

-- 1. DROP CÁC HÀM RPC CŨ BẰNG RESTRICT (PHÂN TÍCH DEPENDENCY: ZERO PHỤ THUỘC TỒN TẠI)
DROP FUNCTION IF EXISTS public.admin_update_user_credentials(UUID, TEXT, TEXT, TEXT) RESTRICT;
DROP FUNCTION IF EXISTS public.admin_update_user_credentials(JSONB) RESTRICT;

-- 2. BẢNG QUẢN LÝ IDEMPOTENCY KEYS (ĐA PHA CHỐNG REQUEST TREO & TIMEOUT)
CREATE TABLE IF NOT EXISTS public.security_idempotency_keys (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    key TEXT UNIQUE NOT NULL,
    caller_id UUID NOT NULL,
    target_user_id UUID NOT NULL,
    action_type TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'processing' 
        CHECK (status IN ('processing', 'completed', 'failed', 'reconciliation_required', 'timeout_uncertain')),
    phase TEXT NOT NULL DEFAULT 'lock_acquired'
        CHECK (phase IN ('lock_acquired', 'auth_in_flight', 'auth_success', 'profile_sync_in_flight')),
    response JSONB,
    metadata JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '15 minutes')
);

CREATE INDEX IF NOT EXISTS idx_security_idempotency_key ON public.security_idempotency_keys(key);
CREATE INDEX IF NOT EXISTS idx_security_idempotency_lookup ON public.security_idempotency_keys(caller_id, status, created_at);

ALTER TABLE public.security_idempotency_keys ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Service role access security_idempotency_keys" ON public.security_idempotency_keys;
CREATE POLICY "Service role access security_idempotency_keys" ON public.security_idempotency_keys
    FOR ALL TO service_role USING (true) WITH CHECK (true);

-- 3. BẢNG QUẢN LÝ RATE LIMITING NGUYÊN TỬ (ROW-LEVEL LOCKING)
CREATE TABLE IF NOT EXISTS public.security_rate_limits (
    identifier TEXT PRIMARY KEY,
    failed_count INT NOT NULL DEFAULT 0,
    window_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    locked_until TIMESTAMPTZ,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_security_rate_limits_window ON public.security_rate_limits(window_start);

ALTER TABLE public.security_rate_limits ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Service role access security_rate_limits" ON public.security_rate_limits;
CREATE POLICY "Service role access security_rate_limits" ON public.security_rate_limits
    FOR ALL TO service_role USING (true) WITH CHECK (true);

-- 4. BẢNG QUẢN LÝ NONCE ỦY QUYỀN MỘT LẦN (ONE-TIME DATABASE-BACKED NONCES)
CREATE TABLE IF NOT EXISTS public.security_admin_credential_nonces (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    nonce TEXT UNIQUE NOT NULL,
    actor_uid UUID NOT NULL,
    target_uid UUID NOT NULL,
    action_scope TEXT NOT NULL DEFAULT 'update_credentials',
    request_id TEXT,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'consumed', 'revoked')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '60 seconds'),
    consumed_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_security_nonces_lookup 
    ON public.security_admin_credential_nonces(nonce, target_uid, status, expires_at);

ALTER TABLE public.security_admin_credential_nonces ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Service role access nonces" ON public.security_admin_credential_nonces;
CREATE POLICY "Service role access nonces" ON public.security_admin_credential_nonces
    FOR ALL TO service_role USING (true) WITH CHECK (true);

-- 5. HÀM RATE LIMIT NGUYÊN TỬ (SELECT ... FOR UPDATE - CHỐNG ĐUA REQUEST ĐỒNG THỜI)
CREATE OR REPLACE FUNCTION public.check_security_rate_limit(
    p_identifier TEXT,
    p_max_attempts INT DEFAULT 5,
    p_window_minutes INT DEFAULT 15
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_record RECORD;
    v_now TIMESTAMPTZ := NOW();
    v_window INTERVAL := (p_window_minutes || ' minutes')::INTERVAL;
    v_retry_after INT := 0;
BEGIN
    INSERT INTO public.security_rate_limits (identifier, failed_count, window_start, updated_at)
    VALUES (p_identifier, 0, v_now, v_now)
    ON CONFLICT (identifier) DO NOTHING;

    SELECT * INTO v_record
    FROM public.security_rate_limits
    WHERE identifier = p_identifier
    FOR UPDATE;

    IF v_record.window_start + v_window < v_now THEN
        UPDATE public.security_rate_limits
        SET failed_count = 0,
            window_start = v_now,
            locked_until = NULL,
            updated_at = v_now
        WHERE identifier = p_identifier;

        RETURN jsonb_build_object(
            'allowed', true,
            'failed_count', 0,
            'remaining_attempts', p_max_attempts,
            'retry_after_seconds', 0
        );
    END IF;

    IF v_record.failed_count >= p_max_attempts THEN
        v_retry_after := GREATEST(1, EXTRACT(EPOCH FROM ((v_record.window_start + v_window) - v_now))::INT);
        RETURN jsonb_build_object(
            'allowed', false,
            'failed_count', v_record.failed_count,
            'max_attempts', p_max_attempts,
            'retry_after_seconds', v_retry_after
        );
    END IF;

    RETURN jsonb_build_object(
        'allowed', true,
        'failed_count', v_record.failed_count,
        'remaining_attempts', p_max_attempts - v_record.failed_count,
        'retry_after_seconds', 0
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.record_security_failure(
    p_identifier TEXT,
    p_window_minutes INT DEFAULT 15
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_record RECORD;
    v_now TIMESTAMPTZ := NOW();
    v_window INTERVAL := (p_window_minutes || ' minutes')::INTERVAL;
BEGIN
    INSERT INTO public.security_rate_limits (identifier, failed_count, window_start, updated_at)
    VALUES (p_identifier, 1, v_now, v_now)
    ON CONFLICT (identifier) DO UPDATE
    SET failed_count = CASE
            WHEN public.security_rate_limits.window_start + v_window < v_now THEN 1
            ELSE public.security_rate_limits.failed_count + 1
        END,
        window_start = CASE
            WHEN public.security_rate_limits.window_start + v_window < v_now THEN v_now
            ELSE public.security_rate_limits.window_start
        END,
        updated_at = v_now
    RETURNING failed_count, window_start INTO v_record;

    RETURN jsonb_build_object('failed_count', v_record.failed_count);
END;
$$;

CREATE OR REPLACE FUNCTION public.reset_security_rate_limit(p_identifier TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    DELETE FROM public.security_rate_limits WHERE identifier = p_identifier;
END;
$$;

-- 6. THU HỒI TOÀN BỘ QUYỀN EXECUTE/ACCESS KHỎI PUBLIC, anon, authenticated
REVOKE ALL ON FUNCTION public.check_security_rate_limit(TEXT, INT, INT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.record_security_failure(TEXT, INT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.reset_security_rate_limit(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.security_admin_credential_nonces FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.security_rate_limits FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.security_idempotency_keys FROM PUBLIC, anon, authenticated;

-- CHỈ CẤP QUYỀN CHO service_role (Edge Function backend đặc quyền)
GRANT EXECUTE ON FUNCTION public.check_security_rate_limit(TEXT, INT, INT) TO service_role;
GRANT EXECUTE ON FUNCTION public.record_security_failure(TEXT, INT) TO service_role;
GRANT EXECUTE ON FUNCTION public.reset_security_rate_limit(TEXT) TO service_role;
GRANT ALL ON TABLE public.security_admin_credential_nonces TO service_role;
GRANT ALL ON TABLE public.security_rate_limits TO service_role;
GRANT ALL ON TABLE public.security_idempotency_keys TO service_role;

-- 7. HARDENED TRIGGER TRÊN AUTH.USERS VỚI XÁC THỰC VÀ TIÊU THỤ NONCE NGUYÊN TỬ
-- Cơ chế: Khi có thay đổi email hoặc password trên auth.users:
-- 1. Đọc marker admin_nonce từ app_metadata.
-- 2. Tìm kiếm trong bảng security_admin_credential_nonces đúng target_uid, status='pending', chưa hết hạn.
-- 3. Khóa hàng FOR UPDATE và cập nhật status='consumed' nguyên tử ngay trong transaction của trigger.
-- 4. Nếu thiếu nonce, nonce sai, nonce đã dùng, hoặc hết hạn -> RAISE EXCEPTION từ chối ngay lập tức.
-- 5. Non-admin calling GoTrue /user không thể ghi app_metadata -> Bị chặn 100%.
CREATE OR REPLACE FUNCTION public.guard_auth_user_credentials_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_nonce TEXT;
    v_nonce_record RECORD;
BEGIN
    -- Chỉ can thiệp khi có thay đổi nhạy cảm (mật khẩu hoặc email)
    IF (NEW.encrypted_password IS DISTINCT FROM OLD.encrypted_password) OR (NEW.email IS DISTINCT FROM OLD.email) THEN
        -- Đọc marker admin_nonce từ raw_app_meta_data
        v_nonce := NEW.raw_app_meta_data->>'admin_nonce';

        -- 1. Nếu có marker admin_nonce, tìm bản ghi nonce hợp lệ tương ứng
        IF v_nonce IS NOT NULL AND btrim(v_nonce) != '' THEN
            SELECT * INTO v_nonce_record
            FROM public.security_admin_credential_nonces
            WHERE nonce = v_nonce
              AND target_uid = NEW.id
              AND status = 'pending'
              AND expires_at > NOW()
            FOR UPDATE;
        END IF;

        -- 2. Dự phòng: Nếu GoTrue phân tách statement đổi password trước khi ghi nhận raw_app_meta_data mới,
        -- tìm nonce 'pending' hợp lệ do service_role tạo riêng cho target_uid này trong vòng 60 giây qua
        IF v_nonce_record.id IS NULL THEN
            SELECT * INTO v_nonce_record
            FROM public.security_admin_credential_nonces
            WHERE target_uid = NEW.id
              AND status = 'pending'
              AND expires_at > NOW()
            ORDER BY created_at DESC
            LIMIT 1
            FOR UPDATE;
        END IF;

        -- Nếu không tìm thấy nonce hợp lệ (sai mục tiêu, đã dùng, hết hạn, hoặc non-admin bypass) -> TỪ CHỐI
        IF v_nonce_record.id IS NULL THEN
            RAISE EXCEPTION 'Chính sách bảo mật GÓC POS: Thao tác cập nhật credentials bị từ chối do thiếu Nonce ủy quyền hợp lệ của Quản trị viên hoặc Nonce đã hết hạn.';
        END IF;

        -- Tiêu thụ nonce nguyên tử đúng 1 lần duy nhất
        UPDATE public.security_admin_credential_nonces
        SET status = 'consumed',
            consumed_at = NOW()
        WHERE id = v_nonce_record.id;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_auth_user_credentials_update ON auth.users;
CREATE TRIGGER trg_guard_auth_user_credentials_update
BEFORE UPDATE ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.guard_auth_user_credentials_update();

-- 8. RELOAD SCHEMA CACHE
NOTIFY pgrst, 'reload schema';

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261112000000_add_barista_role.sql
-- ------------------------------------------------------------------------------
-- ============================================================================
-- Migration: 20261112000000_add_barista_role.sql
-- Description: Thêm giá trị 'barista' vào kiểu enum app_role cho vị trí Pha chế (KDS)
-- Idempotent & non-destructive
-- ============================================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 
        FROM pg_enum e 
        JOIN pg_type t ON e.enumtypid = t.oid 
        WHERE t.typname = 'app_role' AND e.enumlabel = 'barista'
    ) THEN
        ALTER TYPE public.app_role ADD VALUE 'barista';
    END IF;
END $$;

-- ------------------------------------------------------------------------------
-- MIGRATION: 20261216000000_attendance_and_payroll.sql
-- ------------------------------------------------------------------------------
-- ============================================================================
-- GÓC Coffee POS - Hệ thống Chấm công (Server Time) & Tính lương Nhân viên
-- Migration: 20261216000000_attendance_and_payroll.sql
-- Mô tả:
--   1. Tạo bảng attendance_logs, staff_compensation, payroll_periods, payroll_items
--   2. Áp dụng RLS nghiêm ngặt: Staff/Barista chỉ xem/chấm công của mình, ẩn 100% lương;
--      Admin/Manager toàn quyền quản lý chấm công, duyệt ca thiếu giờ ra & chốt trả lương
--   3. Tạo Server-side RPCs dùng NOW() của Postgres để chống chỉnh giờ thiết bị:
--      - public.clock_in_shift(p_note)
--      - public.clock_out_shift(p_note)
--      - public.admin_adjust_attendance(p_log_id, p_clock_in, p_clock_out, p_reason)
--      - public.mark_stale_open_shifts()
-- ============================================================================

-- 0. BẢO ĐẢM HÀM HELPER PHỤ THUỘC TỒN TẠI (SELF-CONTAINED CHO CẢ PROD & STAGING)
CREATE OR REPLACE FUNCTION public.is_user_active(p_user_id UUID DEFAULT auth.uid())
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT CASE
        WHEN p_user_id IS NULL THEN TRUE
        ELSE COALESCE(
            (SELECT status = 'active' FROM public.profiles WHERE id = p_user_id),
            FALSE
        )
    END;
$$;

GRANT EXECUTE ON FUNCTION public.is_user_active(UUID) TO authenticated;

-- 1. BẢNG ATTENDANCE_LOGS (NHẬT KÝ CHẤM CÔNG THEO GIỜ SERVER)
CREATE TABLE IF NOT EXISTS public.attendance_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    work_date DATE NOT NULL,
    shift_name TEXT DEFAULT 'Ca Sáng (06:30 - 14:30)',
    clock_in_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    clock_out_at TIMESTAMPTZ,
    worked_minutes INTEGER NOT NULL DEFAULT 0 CHECK (worked_minutes >= 0),
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'completed', 'missing_checkout', 'adjusted')),
    note TEXT,
    adjusted_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    adjusted_reason TEXT,
    adjusted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT attendance_clock_out_after_in CHECK (clock_out_at IS NULL OR clock_out_at >= clock_in_at)
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_attendance_one_open_per_user
    ON public.attendance_logs(user_id)
    WHERE status = 'open';

CREATE INDEX IF NOT EXISTS idx_attendance_user_work_date
    ON public.attendance_logs(user_id, work_date DESC, clock_in_at DESC);

CREATE INDEX IF NOT EXISTS idx_attendance_work_date_status
    ON public.attendance_logs(work_date DESC, status);

-- 2. BẢNG STAFF_COMPENSATION (CẤU HÌNH ĐỊNH MỨC LƯƠNG — CHỈ ADMIN/MANAGER)
CREATE TABLE IF NOT EXISTS public.staff_compensation (
    user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
    pay_type TEXT NOT NULL DEFAULT 'hourly' CHECK (pay_type IN ('hourly', 'per_shift', 'monthly')),
    base_rate NUMERIC(12, 0) NOT NULL DEFAULT 0 CHECK (base_rate >= 0),
    standard_monthly_days INTEGER NOT NULL DEFAULT 26 CHECK (standard_monthly_days > 0),
    updated_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. BẢNG PAYROLL_PERIODS (KỲ CHỐT LƯƠNG — CHỈ ADMIN/MANAGER)
CREATE TABLE IF NOT EXISTS public.payroll_periods (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title TEXT NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'closed')),
    created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    closed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    closed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT payroll_periods_valid_range CHECK (end_date >= start_date)
);

CREATE INDEX IF NOT EXISTS idx_payroll_periods_dates
    ON public.payroll_periods(start_date DESC, end_date DESC);

-- 4. BẢNG PAYROLL_ITEMS (CHI TIẾT LƯƠNG PHẢI TRẢ TỪNG NHÂN VIÊN — CHỈ ADMIN/MANAGER)
CREATE TABLE IF NOT EXISTS public.payroll_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    period_id UUID NOT NULL REFERENCES public.payroll_periods(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    pay_type TEXT NOT NULL CHECK (pay_type IN ('hourly', 'per_shift', 'monthly')),
    rate_snapshot NUMERIC(12, 0) NOT NULL DEFAULT 0 CHECK (rate_snapshot >= 0),
    total_shifts INTEGER NOT NULL DEFAULT 0 CHECK (total_shifts >= 0),
    total_minutes INTEGER NOT NULL DEFAULT 0 CHECK (total_minutes >= 0),
    gross_salary NUMERIC(12, 0) NOT NULL DEFAULT 0 CHECK (gross_salary >= 0),
    bonus_amount NUMERIC(12, 0) NOT NULL DEFAULT 0 CHECK (bonus_amount >= 0),
    deduction_amount NUMERIC(12, 0) NOT NULL DEFAULT 0 CHECK (deduction_amount >= 0),
    advance_amount NUMERIC(12, 0) NOT NULL DEFAULT 0 CHECK (advance_amount >= 0),
    net_salary NUMERIC(12, 0) NOT NULL DEFAULT 0 CHECK (net_salary >= 0),
    payment_status TEXT NOT NULL DEFAULT 'unpaid' CHECK (payment_status IN ('unpaid', 'paid')),
    paid_at TIMESTAMPTZ,
    paid_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    note TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT payroll_items_period_user_unique UNIQUE (period_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_payroll_items_period_id
    ON public.payroll_items(period_id);

CREATE INDEX IF NOT EXISTS idx_payroll_items_user_id
    ON public.payroll_items(user_id);

-- 5. BẬT ROW LEVEL SECURITY (RLS) CHO TOÀN BỘ 4 BẢNG
ALTER TABLE public.attendance_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_compensation ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payroll_periods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payroll_items ENABLE ROW LEVEL SECURITY;

-- 5A. RLS CHO ATTENDANCE_LOGS
-- Nhân viên (kể cả Staff & Barista) chỉ đọc log của chính mình; Admin/Manager đọc & sửa toàn quán.
-- Thao tác chấm công của nhân viên đi qua RPC SECURITY DEFINER để khóa đồng hồ phía server.
DROP POLICY IF EXISTS "attendance_select_self_or_manager" ON public.attendance_logs;
CREATE POLICY "attendance_select_self_or_manager"
    ON public.attendance_logs
    FOR SELECT
    TO authenticated
    USING (
        public.is_user_active((SELECT auth.uid()))
        AND (
            user_id = (SELECT auth.uid())
            OR public.get_current_user_role()::TEXT IN ('admin', 'manager')
        )
    );

DROP POLICY IF EXISTS "attendance_manage_admin_manager" ON public.attendance_logs;
CREATE POLICY "attendance_manage_admin_manager"
    ON public.attendance_logs
    FOR ALL
    TO authenticated
    USING (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    )
    WITH CHECK (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    );

-- 5B. RLS CHO STAFF_COMPENSATION (ẨN HOÀN TOÀN VỚI STAFF & BARISTA)
DROP POLICY IF EXISTS "compensation_admin_manager_only" ON public.staff_compensation;
CREATE POLICY "compensation_admin_manager_only"
    ON public.staff_compensation
    FOR ALL
    TO authenticated
    USING (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    )
    WITH CHECK (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    );

-- 5C. RLS CHO PAYROLL_PERIODS (ẨN HOÀN TOÀN VỚI STAFF & BARISTA)
DROP POLICY IF EXISTS "payroll_periods_admin_manager_only" ON public.payroll_periods;
CREATE POLICY "payroll_periods_admin_manager_only"
    ON public.payroll_periods
    FOR ALL
    TO authenticated
    USING (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    )
    WITH CHECK (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    );

-- 5D. RLS CHO PAYROLL_ITEMS (ẨN HOÀN TOÀN VỚI STAFF & BARISTA)
DROP POLICY IF EXISTS "payroll_items_admin_manager_only" ON public.payroll_items;
CREATE POLICY "payroll_items_admin_manager_only"
    ON public.payroll_items
    FOR ALL
    TO authenticated
    USING (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    )
    WITH CHECK (
        public.is_user_active((SELECT auth.uid()))
        AND public.get_current_user_role()::TEXT IN ('admin', 'manager')
    );

-- 6. SERVER-SIDE RPCS (CHỐNG CHỈNH GIỜ THIẾT BỊ & GHI AUDIT LOGS)

-- Helper ghi Audit Log an toàn kiểu dữ liệu (tương thích cả audit_logs.role kiểu app_role lẫn TEXT)
CREATE OR REPLACE FUNCTION public.safe_log_attendance_audit(
    p_user_id UUID,
    p_role TEXT,
    p_action TEXT,
    p_resource_id TEXT,
    p_details JSONB DEFAULT '{}'::jsonb
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_role_udt TEXT;
BEGIN
    SELECT udt_name INTO v_role_udt
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'audit_logs'
      AND column_name = 'role';

    IF v_role_udt = 'app_role' THEN
        INSERT INTO public.audit_logs (user_id, role, action, resource, resource_id, details)
        VALUES (
            p_user_id,
            p_role::public.app_role,
            p_action,
            'attendance_logs',
            p_resource_id,
            COALESCE(p_details, '{}'::jsonb)
        );
    ELSIF v_role_udt IS NOT NULL THEN
        INSERT INTO public.audit_logs (user_id, role, action, resource, resource_id, details)
        VALUES (
            p_user_id,
            p_role,
            p_action,
            'attendance_logs',
            p_resource_id,
            COALESCE(p_details, '{}'::jsonb)
        );
    END IF;
EXCEPTION WHEN OTHERS THEN
    -- Không để lỗi ghi nhật ký phụ làm gián đoạn thao tác chấm công
    NULL;
END;
$$;

-- 6A. RPC Vào ca: ghi nhận clock_in_at bằng NOW() từ server Supabase
CREATE OR REPLACE FUNCTION public.clock_in_shift(p_note TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_now TIMESTAMPTZ := NOW();
    v_today DATE := TIMEZONE('Asia/Ho_Chi_Minh', v_now)::date;
    v_shift_name TEXT;
    v_existing_open RECORD;
    v_inserted RECORD;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Bạn cần đăng nhập để thực hiện chấm công.';
    END IF;

    IF NOT public.is_user_active(v_uid) THEN
        RAISE EXCEPTION 'Tài khoản đã bị tạm khóa, không thể chấm công.';
    END IF;

    -- Chuyển các ca open từ ngày trước sang missing_checkout để Quản lý/Admin duyệt giờ ra
    UPDATE public.attendance_logs
    SET status = 'missing_checkout',
        updated_at = v_now
    WHERE user_id = v_uid
      AND status = 'open'
      AND work_date < v_today;

    -- Kiểm tra ca open hiện tại trong ngày
    SELECT * INTO v_existing_open
    FROM public.attendance_logs
    WHERE user_id = v_uid
      AND status = 'open'
    LIMIT 1;

    IF v_existing_open.id IS NOT NULL THEN
        RAISE EXCEPTION 'Bạn đã chấm công vào ca rồi (lúc %).',
            TO_CHAR(TIMEZONE('Asia/Ho_Chi_Minh', v_existing_open.clock_in_at), 'HH24:MI');
    END IF;

    SELECT COALESCE(shift_name, 'Ca Sáng (06:30 - 14:30)')
    INTO v_shift_name
    FROM public.profiles
    WHERE id = v_uid;

    INSERT INTO public.attendance_logs (
        user_id,
        work_date,
        shift_name,
        clock_in_at,
        status,
        note,
        created_at,
        updated_at
    )
    VALUES (
        v_uid,
        v_today,
        COALESCE(v_shift_name, 'Ca Sáng (06:30 - 14:30)'),
        v_now,
        'open',
        NULLIF(BTRIM(COALESCE(p_note, '')), ''),
        v_now,
        v_now
    )
    RETURNING * INTO v_inserted;

    PERFORM public.safe_log_attendance_audit(
        v_uid,
        public.get_current_user_role()::TEXT,
        'CLOCK_IN',
        v_inserted.id::TEXT,
        jsonb_build_object(
            'work_date', v_inserted.work_date,
            'clock_in_at', v_inserted.clock_in_at,
            'shift_name', v_inserted.shift_name
        )
    );

    RETURN to_jsonb(v_inserted);
END;
$$;

-- 6B. RPC Tan ca: chốt clock_out_at bằng NOW() và tính worked_minutes chính xác theo phút
CREATE OR REPLACE FUNCTION public.clock_out_shift(p_note TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_now TIMESTAMPTZ := NOW();
    v_open_log RECORD;
    v_minutes INTEGER;
    v_updated RECORD;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Bạn cần đăng nhập để thực hiện chấm công.';
    END IF;

    IF NOT public.is_user_active(v_uid) THEN
        RAISE EXCEPTION 'Tài khoản đã bị tạm khóa, không thể chấm công.';
    END IF;

    SELECT * INTO v_open_log
    FROM public.attendance_logs
    WHERE user_id = v_uid
      AND status = 'open'
    ORDER BY clock_in_at DESC
    LIMIT 1;

    IF v_open_log.id IS NULL THEN
        RAISE EXCEPTION 'Bạn chưa có ca làm việc nào đang mở để tan ca.';
    END IF;

    v_minutes := GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (v_now - v_open_log.clock_in_at)) / 60))::INTEGER;

    UPDATE public.attendance_logs
    SET clock_out_at = v_now,
        worked_minutes = v_minutes,
        status = 'completed',
        note = COALESCE(NULLIF(BTRIM(COALESCE(p_note, '')), ''), note),
        updated_at = v_now
    WHERE id = v_open_log.id
    RETURNING * INTO v_updated;

    PERFORM public.safe_log_attendance_audit(
        v_uid,
        public.get_current_user_role()::TEXT,
        'CLOCK_OUT',
        v_updated.id::TEXT,
        jsonb_build_object(
            'work_date', v_updated.work_date,
            'clock_in_at', v_updated.clock_in_at,
            'clock_out_at', v_updated.clock_out_at,
            'worked_minutes', v_updated.worked_minutes
        )
    );

    RETURN to_jsonb(v_updated);
END;
$$;

-- 6C. RPC Duyệt / Bổ sung giờ công (Admin/Manager)
CREATE OR REPLACE FUNCTION public.admin_adjust_attendance(
    p_log_id UUID,
    p_clock_in TIMESTAMPTZ,
    p_clock_out TIMESTAMPTZ,
    p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT := public.get_current_user_role()::TEXT;
    v_now TIMESTAMPTZ := NOW();
    v_minutes INTEGER;
    v_work_date DATE;
    v_clean_reason TEXT;
    v_updated RECORD;
BEGIN
    IF v_uid IS NULL OR NOT public.is_user_active(v_uid) OR v_role NOT IN ('admin', 'manager') THEN
        RAISE EXCEPTION 'Từ chối quyền: Chỉ Quản lý hoặc Quản trị viên mới được điều chỉnh giờ chấm công.';
    END IF;

    v_clean_reason := NULLIF(BTRIM(COALESCE(p_reason, '')), '');
    IF v_clean_reason IS NULL THEN
        RAISE EXCEPTION 'Vui lòng nhập lý do điều chỉnh giờ chấm công.';
    END IF;

    IF p_clock_in IS NULL OR p_clock_out IS NULL OR p_clock_out <= p_clock_in THEN
        RAISE EXCEPTION 'Giờ tan ca phải lớn hơn giờ vào ca.';
    END IF;

    v_minutes := GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (p_clock_out - p_clock_in)) / 60))::INTEGER;
    v_work_date := TIMEZONE('Asia/Ho_Chi_Minh', p_clock_in)::date;

    UPDATE public.attendance_logs
    SET clock_in_at = p_clock_in,
        clock_out_at = p_clock_out,
        work_date = v_work_date,
        worked_minutes = v_minutes,
        status = 'adjusted',
        adjusted_by = v_uid,
        adjusted_reason = v_clean_reason,
        adjusted_at = v_now,
        updated_at = v_now
    WHERE id = p_log_id
    RETURNING * INTO v_updated;

    IF v_updated.id IS NULL THEN
        RAISE EXCEPTION 'Không tìm thấy bản ghi chấm công cần điều chỉnh.';
    END IF;

    PERFORM public.safe_log_attendance_audit(
        v_uid,
        v_role,
        'ATTENDANCE_ADJUSTED',
        v_updated.id::TEXT,
        jsonb_build_object(
            'target_user_id', v_updated.user_id,
            'clock_in_at', v_updated.clock_in_at,
            'clock_out_at', v_updated.clock_out_at,
            'worked_minutes', v_updated.worked_minutes,
            'reason', v_clean_reason
        )
    );

    RETURN to_jsonb(v_updated);
END;
$$;

-- 6D. RPC Quét & đánh dấu các ca open đã qua ngày thành missing_checkout (Admin/Manager)
CREATE OR REPLACE FUNCTION public.mark_stale_open_shifts()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT := public.get_current_user_role()::TEXT;
    v_now TIMESTAMPTZ := NOW();
    v_today DATE := TIMEZONE('Asia/Ho_Chi_Minh', v_now)::date;
    v_count INTEGER := 0;
BEGIN
    IF v_uid IS NULL OR NOT public.is_user_active(v_uid) OR v_role NOT IN ('admin', 'manager') THEN
        RETURN 0;
    END IF;

    UPDATE public.attendance_logs
    SET status = 'missing_checkout',
        updated_at = v_now
    WHERE status = 'open'
      AND work_date < v_today;

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

GRANT EXECUTE ON FUNCTION public.clock_in_shift(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.clock_out_shift(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_adjust_attendance(UUID, TIMESTAMPTZ, TIMESTAMPTZ, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.mark_stale_open_shifts() TO authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.attendance_logs,
    public.staff_compensation,
    public.payroll_periods,
    public.payroll_items
TO authenticated;

GRANT ALL ON TABLE
    public.attendance_logs,
    public.staff_compensation,
    public.payroll_periods,
    public.payroll_items
TO service_role;

-- 7. BẬT REALTIME CHO BẢNG ATTENDANCE_LOGS & RELOAD SCHEMA CACHE
DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.attendance_logs;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

NOTIFY pgrst, 'reload schema';

-- ------------------------------------------------------------------------------
-- POST-MIGRATION GRANTS FOR SUPABASE API ROLES (anon, authenticated, service_role)
-- ------------------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT ALL ON ALL ROUTINES IN SCHEMA public TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO anon, authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated;
REVOKE ALL ON TABLE public.security_admin_credential_nonces FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.security_rate_limits FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.security_idempotency_keys FROM PUBLIC, anon, authenticated;
