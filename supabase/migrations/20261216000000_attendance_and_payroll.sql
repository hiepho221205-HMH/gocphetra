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
