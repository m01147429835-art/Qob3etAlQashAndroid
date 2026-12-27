-- ============================================================
-- قبعة القش POS — مخطط قاعدة البيانات السحابية (Supabase)
-- إدارة حساب رئيسي واحد (Owner) + عدد غير محدود من حسابات العملاء
-- ============================================================
-- شغّل هذا الملف مرة واحدة من داخل:
-- Supabase Dashboard -> SQL Editor -> New query -> Run
-- ============================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

CREATE TABLE IF NOT EXISTS public.app_accounts (
    username      text PRIMARY KEY CHECK (char_length(trim(username)) >= 3),
    password_hash text NOT NULL,
    display_name  text NOT NULL DEFAULT '',
    role          text NOT NULL CHECK (role IN ('owner', 'user')),
    end_date      date NOT NULL,
    active        boolean NOT NULL DEFAULT true,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now()
);

-- ضمان وجود حساب رئيسي واحد فقط على مستوى قاعدة البيانات
CREATE UNIQUE INDEX IF NOT EXISTS app_accounts_single_owner_idx
    ON public.app_accounts (role)
    WHERE role = 'owner';

-- منع أي قراءة أو تعديل مباشر على الجدول من خارج دوال RPC الآمنة
ALTER TABLE public.app_accounts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_accounts FROM anon, authenticated, public;

-- دالة مساعدة داخلية للتحقق من بيانات الحساب الرئيسي
CREATE OR REPLACE FUNCTION public._pos_verify_owner(p_owner_user text, p_owner_pass text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_hash text;
BEGIN
    SELECT password_hash INTO v_hash
    FROM public.app_accounts
    WHERE username = trim(coalesce(p_owner_user, ''))
      AND role = 'owner'
      AND active = true;

    IF v_hash IS NULL THEN
        RETURN false;
    END IF;

    RETURN v_hash = crypt(coalesce(p_owner_pass, ''), v_hash);
END;
$$;
REVOKE ALL ON FUNCTION public._pos_verify_owner(text, text) FROM anon, authenticated, public;

-- التحقق هل يوجد حساب رئيسي مسجل بالفعل؟
CREATE OR REPLACE FUNCTION public.pos_has_owner()
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
    SELECT EXISTS (SELECT 1 FROM public.app_accounts WHERE role = 'owner');
$$;

-- إنشاء الحساب الرئيسي لأول مرة فقط (يُرفض إذا كان هناك حساب رئيسي مسبقاً)
CREATE OR REPLACE FUNCTION public.pos_setup_owner(p_username text, p_password text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user text := trim(coalesce(p_username, ''));
    v_pass text := coalesce(p_password, '');
BEGIN
    IF EXISTS (SELECT 1 FROM public.app_accounts WHERE role = 'owner') THEN
        RETURN jsonb_build_object('ok', false, 'error', 'يوجد حساب رئيسي مسجل بالفعل.');
    END IF;
    IF char_length(v_user) < 3 OR char_length(v_pass) < 4 THEN
        RETURN jsonb_build_object('ok', false, 'error', 'اسم المستخدم 3 أحرف على الأقل وكلمة المرور 4 أحرف على الأقل.');
    END IF;

    INSERT INTO public.app_accounts (username, password_hash, display_name, role, end_date, active)
    VALUES (
        v_user,
        crypt(v_pass, gen_salt('bf')),
        'الحساب الرئيسي',
        'owner',
        DATE '2099-12-31',
        true
    );

    RETURN jsonb_build_object(
        'ok', true,
        'account', jsonb_build_object(
            'username', v_user,
            'displayName', 'الحساب الرئيسي',
            'role', 'owner',
            'endDate', '2099-12-31',
            'active', true
        )
    );
END;
$$;

-- تسجيل الدخول والتحقق من الصلاحية باستخدام تاريخ السيرفر (CURRENT_DATE)
CREATE OR REPLACE FUNCTION public.pos_login(p_username text, p_password text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user text := trim(coalesce(p_username, ''));
    v_pass text := coalesce(p_password, '');
    v_row  public.app_accounts%ROWTYPE;
BEGIN
    SELECT * INTO v_row FROM public.app_accounts WHERE username = v_user;
    IF NOT FOUND OR v_row.password_hash <> crypt(v_pass, v_row.password_hash) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'اسم المستخدم أو كلمة المرور غير صحيحة.');
    END IF;

    IF v_row.active = false THEN
        RETURN jsonb_build_object('ok', false, 'error', 'هذا الحساب موقوف مؤقتاً. تواصل مع الإدارة.');
    END IF;

    IF v_row.role = 'user' AND CURRENT_DATE > v_row.end_date THEN
        RETURN jsonb_build_object(
            'ok', false,
            'error', 'انتهى اشتراك هذا الحساب بتاريخ ' || to_char(v_row.end_date, 'YYYY-MM-DD') || '. تواصل مع الإدارة للتجديد.'
        );
    END IF;

    RETURN jsonb_build_object(
        'ok', true,
        'serverDate', to_char(CURRENT_DATE, 'YYYY-MM-DD'),
        'account', jsonb_build_object(
            'username', v_row.username,
            'displayName', CASE WHEN v_row.display_name <> '' THEN v_row.display_name ELSE v_row.username END,
            'role', v_row.role,
            'endDate', to_char(v_row.end_date, 'YYYY-MM-DD'),
            'active', v_row.active
        )
    );
END;
$$;

-- عرض قائمة حسابات العملاء (للحساب الرئيسي فقط - بدون كلمات المرور)
CREATE OR REPLACE FUNCTION public.pos_list_users(p_owner_user text, p_owner_pass text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_users jsonb;
BEGIN
    IF NOT public._pos_verify_owner(p_owner_user, p_owner_pass) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'بيانات الحساب الرئيسي غير صحيحة.');
    END IF;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'username', username,
            'displayName', CASE WHEN display_name <> '' THEN display_name ELSE username END,
            'endDate', to_char(end_date, 'YYYY-MM-DD'),
            'active', active,
            'createdAt', to_char(created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD')
        ) ORDER BY created_at DESC
    ), '[]'::jsonb)
    INTO v_users
    FROM public.app_accounts
    WHERE role = 'user';

    RETURN jsonb_build_object(
        'ok', true,
        'serverDate', to_char(CURRENT_DATE, 'YYYY-MM-DD'),
        'users', v_users
    );
END;
$$;

-- إنشاء حساب عميل جديد
CREATE OR REPLACE FUNCTION public.pos_create_user(
    p_owner_user text,
    p_owner_pass text,
    p_username text,
    p_password text,
    p_display_name text DEFAULT '',
    p_months integer DEFAULT 1
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user   text := trim(coalesce(p_username, ''));
    v_pass   text := coalesce(p_password, '');
    v_name   text := trim(coalesce(p_display_name, ''));
    v_months integer := GREATEST(1, coalesce(p_months, 1));
    v_end    date;
BEGIN
    IF NOT public._pos_verify_owner(p_owner_user, p_owner_pass) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'غير مصرح.');
    END IF;
    IF char_length(v_user) < 3 OR char_length(v_pass) < 4 THEN
        RETURN jsonb_build_object('ok', false, 'error', 'اسم المستخدم 3 أحرف على الأقل وكلمة المرور 4 أحرف على الأقل.');
    END IF;
    IF EXISTS (SELECT 1 FROM public.app_accounts WHERE username = v_user) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'اسم المستخدم موجود بالفعل.');
    END IF;

    v_end := (CURRENT_DATE + make_interval(months => v_months))::date;

    INSERT INTO public.app_accounts (username, password_hash, display_name, role, end_date, active)
    VALUES (
        v_user,
        crypt(v_pass, gen_salt('bf')),
        CASE WHEN v_name <> '' THEN v_name ELSE v_user END,
        'user',
        v_end,
        true
    );

    RETURN jsonb_build_object(
        'ok', true,
        'endDate', to_char(v_end, 'YYYY-MM-DD')
    );
END;
$$;

-- تجديد اشتراك عميل بعدد شهور محدد
CREATE OR REPLACE FUNCTION public.pos_renew_user(
    p_owner_user text,
    p_owner_pass text,
    p_username text,
    p_months integer DEFAULT 1
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user   text := trim(coalesce(p_username, ''));
    v_months integer := GREATEST(1, coalesce(p_months, 1));
    v_end    date;
BEGIN
    IF NOT public._pos_verify_owner(p_owner_user, p_owner_pass) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'غير مصرح.');
    END IF;

    UPDATE public.app_accounts
    SET end_date = (GREATEST(end_date, CURRENT_DATE) + make_interval(months => v_months))::date,
        active = true,
        updated_at = now()
    WHERE username = v_user AND role = 'user'
    RETURNING end_date INTO v_end;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'error', 'الحساب غير موجود.');
    END IF;

    RETURN jsonb_build_object('ok', true, 'endDate', to_char(v_end, 'YYYY-MM-DD'));
END;
$$;

-- تفعيل أو إيقاف حساب عميل مؤقتاً
CREATE OR REPLACE FUNCTION public.pos_toggle_user(
    p_owner_user text,
    p_owner_pass text,
    p_username text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user   text := trim(coalesce(p_username, ''));
    v_active boolean;
BEGIN
    IF NOT public._pos_verify_owner(p_owner_user, p_owner_pass) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'غير مصرح.');
    END IF;

    UPDATE public.app_accounts
    SET active = NOT active,
        updated_at = now()
    WHERE username = v_user AND role = 'user'
    RETURNING active INTO v_active;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'error', 'الحساب غير موجود.');
    END IF;

    RETURN jsonb_build_object('ok', true, 'active', v_active);
END;
$$;

-- تغيير كلمة مرور عميل
CREATE OR REPLACE FUNCTION public.pos_reset_user_password(
    p_owner_user text,
    p_owner_pass text,
    p_username text,
    p_new_password text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user text := trim(coalesce(p_username, ''));
    v_pass text := coalesce(p_new_password, '');
BEGIN
    IF NOT public._pos_verify_owner(p_owner_user, p_owner_pass) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'غير مصرح.');
    END IF;
    IF char_length(v_pass) < 4 THEN
        RETURN jsonb_build_object('ok', false, 'error', 'كلمة المرور 4 أحرف على الأقل.');
    END IF;

    UPDATE public.app_accounts
    SET password_hash = crypt(v_pass, gen_salt('bf')),
        updated_at = now()
    WHERE username = v_user AND role = 'user';

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'error', 'الحساب غير موجود.');
    END IF;

    RETURN jsonb_build_object('ok', true);
END;
$$;

-- حذف حساب عميل
CREATE OR REPLACE FUNCTION public.pos_delete_user(
    p_owner_user text,
    p_owner_pass text,
    p_username text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user text := trim(coalesce(p_username, ''));
BEGIN
    IF NOT public._pos_verify_owner(p_owner_user, p_owner_pass) THEN
        RETURN jsonb_build_object('ok', false, 'error', 'غير مصرح.');
    END IF;

    DELETE FROM public.app_accounts WHERE username = v_user AND role = 'user';
    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'error', 'الحساب غير موجود.');
    END IF;

    RETURN jsonb_build_object('ok', true);
END;
$$;

-- السماح باستدعاء دوال RPC العامة فقط عبر مفتاح anon / publishable
GRANT EXECUTE ON FUNCTION public.pos_has_owner() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_setup_owner(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_login(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_list_users(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_create_user(text, text, text, text, text, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_renew_user(text, text, text, integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_toggle_user(text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_reset_user_password(text, text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pos_delete_user(text, text, text) TO anon, authenticated;
