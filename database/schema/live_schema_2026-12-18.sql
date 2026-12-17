-- Snapshot of the live "public" schema, taken 2026-12-18 with pg_dump 18 (server 17.12).
-- REFERENCE ONLY. Do not run this against the live database: these objects already exist there.
-- Structure only, no rows. See docs/migration-strategy.md.

-- Supabase-only "pg_attver" column settings are omitted.

--
-- PostgreSQL database dump
--


-- Dumped from database version 17.12
-- Dumped by pg_dump version 18.3

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: pg_database_owner
--

CREATE SCHEMA public;


ALTER SCHEMA public OWNER TO pg_database_owner;

--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: pg_database_owner
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: current_timestamp_ist(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.current_timestamp_ist() RETURNS timestamp with time zone
    LANGUAGE sql STABLE
    AS $$
    SELECT NOW();
$$;


ALTER FUNCTION public.current_timestamp_ist() OWNER TO postgres;

--
-- Name: rls_auto_enable(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.rls_auto_enable() RETURNS event_trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  cmd record;
  tbl name;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        SELECT c.relname INTO tbl FROM pg_catalog.pg_class c WHERE c.oid = cmd.objid;
        EXECUTE format('alter table if exists %I.%I enable row level security', cmd.schema_name, tbl);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$$;


ALTER FUNCTION public.rls_auto_enable() OWNER TO postgres;

--
-- Name: set_updated_at(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.set_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.set_updated_at() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: account_ledger_entries; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.account_ledger_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    transaction_id uuid NOT NULL,
    account_id uuid NOT NULL,
    entry_type text NOT NULL,
    amount numeric(14,2) NOT NULL,
    entry_date date NOT NULL,
    description text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT account_ledger_entries_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT account_ledger_entries_entry_type_check CHECK ((entry_type = ANY (ARRAY['debit'::text, 'credit'::text])))
);


ALTER TABLE public.account_ledger_entries OWNER TO postgres;

--
-- Name: account_transactions; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.account_transactions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    transaction_number text NOT NULL,
    transaction_type text NOT NULL,
    payment_id uuid,
    source_account_id uuid NOT NULL,
    destination_account_id uuid,
    transaction_date date NOT NULL,
    amount numeric(14,2) NOT NULL,
    description text,
    status text DEFAULT 'draft'::text NOT NULL,
    posted_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT account_transactions_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT account_transactions_check CHECK ((((transaction_type = 'supplier_payment'::text) AND (payment_id IS NOT NULL) AND (destination_account_id IS NULL)) OR ((transaction_type = 'account_transfer'::text) AND (payment_id IS NULL) AND (destination_account_id IS NOT NULL) AND (source_account_id <> destination_account_id)))),
    CONSTRAINT account_transactions_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'posted'::text, 'reversed'::text]))),
    CONSTRAINT account_transactions_transaction_type_check CHECK ((transaction_type = ANY (ARRAY['supplier_payment'::text, 'account_transfer'::text])))
);


ALTER TABLE public.account_transactions OWNER TO postgres;

--
-- Name: admin_users; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.admin_users (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    email text NOT NULL,
    password_hash text NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    last_login_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.admin_users OWNER TO postgres;

--
-- Name: admins; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.admins (
    id bigint NOT NULL,
    email text NOT NULL,
    password_hash text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT admins_email_check CHECK ((email = lower(email)))
);


ALTER TABLE public.admins OWNER TO postgres;

--
-- Name: admins_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.admins ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.admins_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: app_settings; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.app_settings (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    setting_key text NOT NULL,
    setting_value jsonb DEFAULT '{}'::jsonb NOT NULL,
    description text,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.app_settings OWNER TO postgres;

--
-- Name: audit_logs; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.audit_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    admin_id uuid,
    action text NOT NULL,
    entity_type text NOT NULL,
    entity_id uuid,
    old_values jsonb,
    new_values jsonb,
    ip_address inet,
    user_agent text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.audit_logs OWNER TO postgres;

--
-- Name: construction_projects; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.construction_projects (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    plot_id uuid NOT NULL,
    project_name text NOT NULL,
    description text,
    start_date date,
    expected_completion_date date,
    actual_completion_date date,
    status text DEFAULT 'not_started'::text NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT construction_projects_check CHECK (((expected_completion_date IS NULL) OR (start_date IS NULL) OR (expected_completion_date >= start_date))),
    CONSTRAINT construction_projects_status_check CHECK ((status = ANY (ARRAY['not_started'::text, 'in_progress'::text, 'on_hold'::text, 'completed'::text, 'cancelled'::text])))
);


ALTER TABLE public.construction_projects OWNER TO postgres;

--
-- Name: construction_schedules; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.construction_schedules (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    plot_id uuid NOT NULL,
    title text NOT NULL,
    description text,
    planned_start_date date,
    planned_end_date date,
    actual_start_date date,
    actual_end_date date,
    progress_percentage numeric(5,2) DEFAULT 0 NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT construction_schedules_check CHECK (((planned_start_date IS NULL) OR (planned_end_date IS NULL) OR (planned_end_date >= planned_start_date))),
    CONSTRAINT construction_schedules_check1 CHECK (((actual_start_date IS NULL) OR (actual_end_date IS NULL) OR (actual_end_date >= actual_start_date))),
    CONSTRAINT construction_schedules_progress_percentage_check CHECK (((progress_percentage >= (0)::numeric) AND (progress_percentage <= (100)::numeric))),
    CONSTRAINT construction_schedules_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'in_progress'::text, 'completed'::text, 'on_hold'::text, 'cancelled'::text])))
);


ALTER TABLE public.construction_schedules OWNER TO postgres;

--
-- Name: customers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.customers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    customer_code text NOT NULL,
    full_name text NOT NULL,
    phone text NOT NULL,
    alternate_phone text,
    email text,
    address text,
    notes text,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.customers OWNER TO postgres;

--
-- Name: daily_notes; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.daily_notes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    plot_id uuid NOT NULL,
    note_date date NOT NULL,
    title text,
    work_completed text,
    issues text,
    next_day_plan text,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.daily_notes OWNER TO postgres;

--
-- Name: expense_attachments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.expense_attachments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    expense_id uuid NOT NULL,
    file_name text NOT NULL,
    file_path text NOT NULL,
    file_type text,
    file_size_bytes bigint,
    uploaded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT expense_attachments_file_size_bytes_check CHECK (((file_size_bytes IS NULL) OR (file_size_bytes > 0)))
);


ALTER TABLE public.expense_attachments OWNER TO postgres;

--
-- Name: expense_categories; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.expense_categories (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    category_type text NOT NULL,
    display_order integer DEFAULT 0 NOT NULL,
    is_system boolean DEFAULT true NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT expense_categories_category_type_check CHECK ((category_type = ANY (ARRAY['material'::text, 'labour'::text, 'other'::text])))
);


ALTER TABLE public.expense_categories OWNER TO postgres;

--
-- Name: expense_items; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.expense_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    expense_id uuid NOT NULL,
    category_id uuid NOT NULL,
    material_id uuid,
    item_description text NOT NULL,
    quantity numeric(12,3) DEFAULT 1 NOT NULL,
    unit text,
    unit_price numeric(14,2) DEFAULT 0 NOT NULL,
    line_total numeric(14,2) GENERATED ALWAYS AS (round((quantity * unit_price), 2)) STORED,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT expense_items_quantity_check CHECK ((quantity > (0)::numeric)),
    CONSTRAINT expense_items_unit_price_check CHECK ((unit_price >= (0)::numeric))
);


ALTER TABLE public.expense_items OWNER TO postgres;

--
-- Name: expenses; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.expenses (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    expense_number text NOT NULL,
    plot_id uuid NOT NULL,
    party_id uuid,
    expense_date date NOT NULL,
    invoice_number text,
    invoice_date date,
    description text,
    total_amount numeric(14,2) DEFAULT 0 NOT NULL,
    status text DEFAULT 'draft'::text NOT NULL,
    posted_at timestamp with time zone,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT expenses_check CHECK (((invoice_date IS NULL) OR (invoice_date <= expense_date))),
    CONSTRAINT expenses_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'posted'::text, 'reversed'::text]))),
    CONSTRAINT expenses_total_amount_check CHECK ((total_amount >= (0)::numeric))
);


ALTER TABLE public.expenses OWNER TO postgres;

--
-- Name: financial_accounts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.financial_accounts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    account_name text NOT NULL,
    account_type text NOT NULL,
    institution_name text,
    account_reference text,
    opening_balance numeric(14,2) DEFAULT 0 NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT financial_accounts_account_type_check CHECK ((account_type = ANY (ARRAY['cash'::text, 'bank'::text, 'upi'::text, 'other'::text]))),
    CONSTRAINT financial_accounts_opening_balance_check CHECK ((opening_balance >= (0)::numeric))
);


ALTER TABLE public.financial_accounts OWNER TO postgres;

--
-- Name: idempotency_keys; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.idempotency_keys (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    admin_id uuid NOT NULL,
    idempotency_key text NOT NULL,
    operation text NOT NULL,
    response_data jsonb,
    status text DEFAULT 'processing'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone,
    CONSTRAINT idempotency_keys_status_check CHECK ((status = ANY (ARRAY['processing'::text, 'completed'::text, 'failed'::text])))
);


ALTER TABLE public.idempotency_keys OWNER TO postgres;

--
-- Name: labour_entries; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.labour_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    expense_id uuid NOT NULL,
    category_id uuid NOT NULL,
    entry_date date NOT NULL,
    description text,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.labour_entries OWNER TO postgres;

--
-- Name: labour_entry_workers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.labour_entry_workers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    labour_entry_id uuid NOT NULL,
    worker_id uuid NOT NULL,
    attendance_status text NOT NULL,
    daily_wage_snapshot numeric(14,2) NOT NULL,
    attendance_units numeric(5,2) GENERATED ALWAYS AS (
CASE
    WHEN (attendance_status = 'full_day'::text) THEN 1.00
    WHEN (attendance_status = 'half_day'::text) THEN 0.50
    ELSE 0.00
END) STORED,
    wage_amount numeric(14,2) GENERATED ALWAYS AS (round((daily_wage_snapshot *
CASE
    WHEN (attendance_status = 'full_day'::text) THEN 1.00
    WHEN (attendance_status = 'half_day'::text) THEN 0.50
    ELSE 0.00
END), 2)) STORED,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT labour_entry_workers_attendance_status_check CHECK ((attendance_status = ANY (ARRAY['full_day'::text, 'half_day'::text, 'absent'::text]))),
    CONSTRAINT labour_entry_workers_daily_wage_snapshot_check CHECK ((daily_wage_snapshot >= (0)::numeric))
);


ALTER TABLE public.labour_entry_workers OWNER TO postgres;

--
-- Name: labour_workers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.labour_workers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    party_id uuid NOT NULL,
    worker_code text NOT NULL,
    skill_category text,
    default_daily_wage numeric(14,2) DEFAULT 0 NOT NULL,
    joining_date date,
    is_active boolean DEFAULT true NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT labour_workers_default_daily_wage_check CHECK ((default_daily_wage >= (0)::numeric))
);


ALTER TABLE public.labour_workers OWNER TO postgres;

--
-- Name: materials; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.materials (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    category_id uuid NOT NULL,
    material_name text NOT NULL,
    default_unit text,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.materials OWNER TO postgres;

--
-- Name: parties; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.parties (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    party_code text NOT NULL,
    party_name text NOT NULL,
    phone text,
    alternate_phone text,
    email text,
    address text,
    notes text,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.parties OWNER TO postgres;

--
-- Name: party_role_assignments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.party_role_assignments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    party_id uuid NOT NULL,
    role text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT party_role_assignments_role_check CHECK ((role = ANY (ARRAY['supplier'::text, 'contractor'::text, 'worker'::text])))
);


ALTER TABLE public.party_role_assignments OWNER TO postgres;

--
-- Name: payment_allocations; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.payment_allocations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    payment_id uuid NOT NULL,
    expense_id uuid NOT NULL,
    allocated_amount numeric(14,2) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT payment_allocations_allocated_amount_check CHECK ((allocated_amount > (0)::numeric))
);


ALTER TABLE public.payment_allocations OWNER TO postgres;

--
-- Name: payments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.payments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    payment_number text NOT NULL,
    party_id uuid NOT NULL,
    account_id uuid NOT NULL,
    payment_date date NOT NULL,
    amount numeric(14,2) NOT NULL,
    payment_method text NOT NULL,
    reference_number text,
    description text,
    status text DEFAULT 'draft'::text NOT NULL,
    posted_at timestamp with time zone,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT payments_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT payments_payment_method_check CHECK ((payment_method = ANY (ARRAY['cash'::text, 'bank'::text, 'upi'::text, 'cheque'::text, 'other'::text]))),
    CONSTRAINT payments_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'posted'::text, 'reversed'::text])))
);


ALTER TABLE public.payments OWNER TO postgres;

--
-- Name: plots; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.plots (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    customer_id uuid NOT NULL,
    plot_code text NOT NULL,
    plot_name text NOT NULL,
    location text,
    area_value numeric(12,3),
    area_unit text,
    purchase_amount numeric(14,2) DEFAULT 0 NOT NULL,
    construction_budget numeric(14,2) DEFAULT 0 NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT plots_area_value_check CHECK (((area_value IS NULL) OR (area_value > (0)::numeric))),
    CONSTRAINT plots_construction_budget_check CHECK ((construction_budget >= (0)::numeric)),
    CONSTRAINT plots_purchase_amount_check CHECK ((purchase_amount >= (0)::numeric)),
    CONSTRAINT plots_status_check CHECK ((status = ANY (ARRAY['active'::text, 'on_hold'::text, 'completed'::text, 'cancelled'::text])))
);


ALTER TABLE public.plots OWNER TO postgres;

--
-- Name: scheduled_payments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.scheduled_payments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    party_id uuid NOT NULL,
    expense_id uuid,
    amount numeric(14,2) NOT NULL,
    due_date date NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    description text,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT scheduled_payments_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT scheduled_payments_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'due'::text, 'paid'::text, 'cancelled'::text])))
);


ALTER TABLE public.scheduled_payments OWNER TO postgres;

--
-- Name: sync_devices; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.sync_devices (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    admin_id uuid NOT NULL,
    device_name text,
    device_token_hash text NOT NULL,
    platform text DEFAULT 'android'::text NOT NULL,
    last_synced_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT sync_devices_platform_check CHECK ((platform = ANY (ARRAY['android'::text, 'other'::text])))
);


ALTER TABLE public.sync_devices OWNER TO postgres;

--
-- Name: account_ledger_entries account_ledger_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_ledger_entries
    ADD CONSTRAINT account_ledger_entries_pkey PRIMARY KEY (id);


--
-- Name: account_transactions account_transactions_payment_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_transactions
    ADD CONSTRAINT account_transactions_payment_id_key UNIQUE (payment_id);


--
-- Name: account_transactions account_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_transactions
    ADD CONSTRAINT account_transactions_pkey PRIMARY KEY (id);


--
-- Name: account_transactions account_transactions_transaction_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_transactions
    ADD CONSTRAINT account_transactions_transaction_number_key UNIQUE (transaction_number);


--
-- Name: admin_users admin_users_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.admin_users
    ADD CONSTRAINT admin_users_pkey PRIMARY KEY (id);


--
-- Name: admins admins_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.admins
    ADD CONSTRAINT admins_pkey PRIMARY KEY (id);


--
-- Name: app_settings app_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.app_settings
    ADD CONSTRAINT app_settings_pkey PRIMARY KEY (id);


--
-- Name: app_settings app_settings_setting_key_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.app_settings
    ADD CONSTRAINT app_settings_setting_key_key UNIQUE (setting_key);


--
-- Name: audit_logs audit_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (id);


--
-- Name: construction_projects construction_projects_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.construction_projects
    ADD CONSTRAINT construction_projects_pkey PRIMARY KEY (id);


--
-- Name: construction_projects construction_projects_plot_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.construction_projects
    ADD CONSTRAINT construction_projects_plot_id_key UNIQUE (plot_id);


--
-- Name: construction_schedules construction_schedules_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.construction_schedules
    ADD CONSTRAINT construction_schedules_pkey PRIMARY KEY (id);


--
-- Name: customers customers_customer_code_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_customer_code_key UNIQUE (customer_code);


--
-- Name: customers customers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_pkey PRIMARY KEY (id);


--
-- Name: daily_notes daily_notes_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.daily_notes
    ADD CONSTRAINT daily_notes_pkey PRIMARY KEY (id);


--
-- Name: expense_attachments expense_attachments_file_path_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_attachments
    ADD CONSTRAINT expense_attachments_file_path_key UNIQUE (file_path);


--
-- Name: expense_attachments expense_attachments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_attachments
    ADD CONSTRAINT expense_attachments_pkey PRIMARY KEY (id);


--
-- Name: expense_categories expense_categories_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_categories
    ADD CONSTRAINT expense_categories_name_key UNIQUE (name);


--
-- Name: expense_categories expense_categories_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_categories
    ADD CONSTRAINT expense_categories_pkey PRIMARY KEY (id);


--
-- Name: expense_items expense_items_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_items
    ADD CONSTRAINT expense_items_pkey PRIMARY KEY (id);


--
-- Name: expenses expenses_expense_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expenses
    ADD CONSTRAINT expenses_expense_number_key UNIQUE (expense_number);


--
-- Name: expenses expenses_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expenses
    ADD CONSTRAINT expenses_pkey PRIMARY KEY (id);


--
-- Name: financial_accounts financial_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.financial_accounts
    ADD CONSTRAINT financial_accounts_pkey PRIMARY KEY (id);


--
-- Name: idempotency_keys idempotency_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.idempotency_keys
    ADD CONSTRAINT idempotency_keys_pkey PRIMARY KEY (id);


--
-- Name: labour_entries labour_entries_expense_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entries
    ADD CONSTRAINT labour_entries_expense_id_key UNIQUE (expense_id);


--
-- Name: labour_entries labour_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entries
    ADD CONSTRAINT labour_entries_pkey PRIMARY KEY (id);


--
-- Name: labour_entry_workers labour_entry_workers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entry_workers
    ADD CONSTRAINT labour_entry_workers_pkey PRIMARY KEY (id);


--
-- Name: labour_workers labour_workers_party_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_workers
    ADD CONSTRAINT labour_workers_party_id_key UNIQUE (party_id);


--
-- Name: labour_workers labour_workers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_workers
    ADD CONSTRAINT labour_workers_pkey PRIMARY KEY (id);


--
-- Name: labour_workers labour_workers_worker_code_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_workers
    ADD CONSTRAINT labour_workers_worker_code_key UNIQUE (worker_code);


--
-- Name: materials materials_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.materials
    ADD CONSTRAINT materials_pkey PRIMARY KEY (id);


--
-- Name: parties parties_party_code_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.parties
    ADD CONSTRAINT parties_party_code_key UNIQUE (party_code);


--
-- Name: parties parties_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.parties
    ADD CONSTRAINT parties_pkey PRIMARY KEY (id);


--
-- Name: party_role_assignments party_role_assignments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.party_role_assignments
    ADD CONSTRAINT party_role_assignments_pkey PRIMARY KEY (id);


--
-- Name: payment_allocations payment_allocations_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payment_allocations
    ADD CONSTRAINT payment_allocations_pkey PRIMARY KEY (id);


--
-- Name: payments payments_payment_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_payment_number_key UNIQUE (payment_number);


--
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (id);


--
-- Name: plots plots_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.plots
    ADD CONSTRAINT plots_pkey PRIMARY KEY (id);


--
-- Name: plots plots_plot_code_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.plots
    ADD CONSTRAINT plots_plot_code_key UNIQUE (plot_code);


--
-- Name: scheduled_payments scheduled_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.scheduled_payments
    ADD CONSTRAINT scheduled_payments_pkey PRIMARY KEY (id);


--
-- Name: sync_devices sync_devices_device_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sync_devices
    ADD CONSTRAINT sync_devices_device_token_hash_key UNIQUE (device_token_hash);


--
-- Name: sync_devices sync_devices_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sync_devices
    ADD CONSTRAINT sync_devices_pkey PRIMARY KEY (id);


--
-- Name: idempotency_keys uq_admin_idempotency_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.idempotency_keys
    ADD CONSTRAINT uq_admin_idempotency_key UNIQUE (admin_id, idempotency_key);


--
-- Name: financial_accounts uq_financial_account_name; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.financial_accounts
    ADD CONSTRAINT uq_financial_account_name UNIQUE (account_name);


--
-- Name: labour_entry_workers uq_labour_entry_worker; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entry_workers
    ADD CONSTRAINT uq_labour_entry_worker UNIQUE (labour_entry_id, worker_id);


--
-- Name: account_ledger_entries uq_ledger_transaction_account_side; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_ledger_entries
    ADD CONSTRAINT uq_ledger_transaction_account_side UNIQUE (transaction_id, account_id, entry_type);


--
-- Name: materials uq_material_category_name; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.materials
    ADD CONSTRAINT uq_material_category_name UNIQUE (category_id, material_name);


--
-- Name: party_role_assignments uq_party_role; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.party_role_assignments
    ADD CONSTRAINT uq_party_role UNIQUE (party_id, role);


--
-- Name: payment_allocations uq_payment_expense_allocation; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payment_allocations
    ADD CONSTRAINT uq_payment_expense_allocation UNIQUE (payment_id, expense_id);


--
-- Name: admins_single_row; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX admins_single_row ON public.admins USING btree ((true));


--
-- Name: idx_account_transactions_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_account_transactions_date ON public.account_transactions USING btree (transaction_date DESC);


--
-- Name: idx_account_transactions_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_account_transactions_status ON public.account_transactions USING btree (status);


--
-- Name: idx_account_transactions_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_account_transactions_type ON public.account_transactions USING btree (transaction_type);


--
-- Name: idx_admin_users_email_lower; Type: INDEX; Schema: public; Owner: postgres
--

CREATE UNIQUE INDEX idx_admin_users_email_lower ON public.admin_users USING btree (lower(email));


--
-- Name: idx_audit_logs_created; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_logs_created ON public.audit_logs USING btree (created_at DESC);


--
-- Name: idx_audit_logs_entity; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_logs_entity ON public.audit_logs USING btree (entity_type, entity_id);


--
-- Name: idx_construction_schedules_plot; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_construction_schedules_plot ON public.construction_schedules USING btree (plot_id);


--
-- Name: idx_construction_schedules_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_construction_schedules_status ON public.construction_schedules USING btree (status);


--
-- Name: idx_customers_name; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_customers_name ON public.customers USING btree (full_name);


--
-- Name: idx_customers_phone; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_customers_phone ON public.customers USING btree (phone);


--
-- Name: idx_daily_notes_plot_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_daily_notes_plot_date ON public.daily_notes USING btree (plot_id, note_date DESC);


--
-- Name: idx_expense_attachments_expense; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expense_attachments_expense ON public.expense_attachments USING btree (expense_id);


--
-- Name: idx_expense_categories_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expense_categories_type ON public.expense_categories USING btree (category_type);


--
-- Name: idx_expense_items_category; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expense_items_category ON public.expense_items USING btree (category_id);


--
-- Name: idx_expense_items_expense; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expense_items_expense ON public.expense_items USING btree (expense_id);


--
-- Name: idx_expense_items_material; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expense_items_material ON public.expense_items USING btree (material_id);


--
-- Name: idx_expenses_invoice; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expenses_invoice ON public.expenses USING btree (invoice_number);


--
-- Name: idx_expenses_party; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expenses_party ON public.expenses USING btree (party_id);


--
-- Name: idx_expenses_plot_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expenses_plot_date ON public.expenses USING btree (plot_id, expense_date DESC);


--
-- Name: idx_expenses_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_expenses_status ON public.expenses USING btree (status);


--
-- Name: idx_financial_accounts_active; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_financial_accounts_active ON public.financial_accounts USING btree (is_active);


--
-- Name: idx_financial_accounts_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_financial_accounts_type ON public.financial_accounts USING btree (account_type);


--
-- Name: idx_idempotency_expires; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_idempotency_expires ON public.idempotency_keys USING btree (expires_at);


--
-- Name: idx_labour_entries_category; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_labour_entries_category ON public.labour_entries USING btree (category_id);


--
-- Name: idx_labour_entries_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_labour_entries_date ON public.labour_entries USING btree (entry_date DESC);


--
-- Name: idx_labour_entry_workers_entry; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_labour_entry_workers_entry ON public.labour_entry_workers USING btree (labour_entry_id);


--
-- Name: idx_labour_entry_workers_worker; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_labour_entry_workers_worker ON public.labour_entry_workers USING btree (worker_id);


--
-- Name: idx_labour_workers_active; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_labour_workers_active ON public.labour_workers USING btree (is_active);


--
-- Name: idx_ledger_account_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_ledger_account_date ON public.account_ledger_entries USING btree (account_id, entry_date DESC);


--
-- Name: idx_ledger_transaction; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_ledger_transaction ON public.account_ledger_entries USING btree (transaction_id);


--
-- Name: idx_materials_category; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_materials_category ON public.materials USING btree (category_id);


--
-- Name: idx_parties_name; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_parties_name ON public.parties USING btree (party_name);


--
-- Name: idx_parties_phone; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_parties_phone ON public.parties USING btree (phone);


--
-- Name: idx_party_roles_party; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_party_roles_party ON public.party_role_assignments USING btree (party_id);


--
-- Name: idx_party_roles_role; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_party_roles_role ON public.party_role_assignments USING btree (role);


--
-- Name: idx_payment_allocations_expense; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payment_allocations_expense ON public.payment_allocations USING btree (expense_id);


--
-- Name: idx_payment_allocations_payment; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payment_allocations_payment ON public.payment_allocations USING btree (payment_id);


--
-- Name: idx_payments_account; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payments_account ON public.payments USING btree (account_id);


--
-- Name: idx_payments_party_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payments_party_date ON public.payments USING btree (party_id, payment_date DESC);


--
-- Name: idx_payments_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payments_status ON public.payments USING btree (status);


--
-- Name: idx_plots_customer; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_plots_customer ON public.plots USING btree (customer_id);


--
-- Name: idx_plots_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_plots_status ON public.plots USING btree (status);


--
-- Name: idx_projects_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_projects_status ON public.construction_projects USING btree (status);


--
-- Name: idx_scheduled_payments_due_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_scheduled_payments_due_date ON public.scheduled_payments USING btree (due_date);


--
-- Name: idx_scheduled_payments_expense; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_scheduled_payments_expense ON public.scheduled_payments USING btree (expense_id);


--
-- Name: idx_scheduled_payments_party; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_scheduled_payments_party ON public.scheduled_payments USING btree (party_id);


--
-- Name: idx_scheduled_payments_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_scheduled_payments_status ON public.scheduled_payments USING btree (status);


--
-- Name: idx_sync_devices_admin; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_sync_devices_admin ON public.sync_devices USING btree (admin_id);


--
-- Name: account_transactions trg_account_transactions_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_account_transactions_updated_at BEFORE UPDATE ON public.account_transactions FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: admin_users trg_admin_users_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_admin_users_updated_at BEFORE UPDATE ON public.admin_users FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: construction_schedules trg_construction_schedules_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_construction_schedules_updated_at BEFORE UPDATE ON public.construction_schedules FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: customers trg_customers_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_customers_updated_at BEFORE UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: daily_notes trg_daily_notes_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_daily_notes_updated_at BEFORE UPDATE ON public.daily_notes FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: expense_categories trg_expense_categories_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_expense_categories_updated_at BEFORE UPDATE ON public.expense_categories FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: expenses trg_expenses_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_expenses_updated_at BEFORE UPDATE ON public.expenses FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: financial_accounts trg_financial_accounts_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_financial_accounts_updated_at BEFORE UPDATE ON public.financial_accounts FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: labour_entries trg_labour_entries_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_labour_entries_updated_at BEFORE UPDATE ON public.labour_entries FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: labour_workers trg_labour_workers_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_labour_workers_updated_at BEFORE UPDATE ON public.labour_workers FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: materials trg_materials_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_materials_updated_at BEFORE UPDATE ON public.materials FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: parties trg_parties_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_parties_updated_at BEFORE UPDATE ON public.parties FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: payments trg_payments_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_payments_updated_at BEFORE UPDATE ON public.payments FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: plots trg_plots_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_plots_updated_at BEFORE UPDATE ON public.plots FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: construction_projects trg_projects_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_projects_updated_at BEFORE UPDATE ON public.construction_projects FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: scheduled_payments trg_scheduled_payments_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_scheduled_payments_updated_at BEFORE UPDATE ON public.scheduled_payments FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: sync_devices trg_sync_devices_updated_at; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_sync_devices_updated_at BEFORE UPDATE ON public.sync_devices FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: account_ledger_entries account_ledger_entries_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_ledger_entries
    ADD CONSTRAINT account_ledger_entries_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.financial_accounts(id) ON DELETE RESTRICT;


--
-- Name: account_ledger_entries account_ledger_entries_transaction_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_ledger_entries
    ADD CONSTRAINT account_ledger_entries_transaction_id_fkey FOREIGN KEY (transaction_id) REFERENCES public.account_transactions(id) ON DELETE RESTRICT;


--
-- Name: account_transactions account_transactions_destination_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_transactions
    ADD CONSTRAINT account_transactions_destination_account_id_fkey FOREIGN KEY (destination_account_id) REFERENCES public.financial_accounts(id) ON DELETE RESTRICT;


--
-- Name: account_transactions account_transactions_payment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_transactions
    ADD CONSTRAINT account_transactions_payment_id_fkey FOREIGN KEY (payment_id) REFERENCES public.payments(id) ON DELETE RESTRICT;


--
-- Name: account_transactions account_transactions_source_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.account_transactions
    ADD CONSTRAINT account_transactions_source_account_id_fkey FOREIGN KEY (source_account_id) REFERENCES public.financial_accounts(id) ON DELETE RESTRICT;


--
-- Name: audit_logs audit_logs_admin_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_admin_id_fkey FOREIGN KEY (admin_id) REFERENCES public.admin_users(id) ON DELETE RESTRICT;


--
-- Name: construction_projects construction_projects_plot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.construction_projects
    ADD CONSTRAINT construction_projects_plot_id_fkey FOREIGN KEY (plot_id) REFERENCES public.plots(id) ON DELETE RESTRICT;


--
-- Name: construction_schedules construction_schedules_plot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.construction_schedules
    ADD CONSTRAINT construction_schedules_plot_id_fkey FOREIGN KEY (plot_id) REFERENCES public.plots(id) ON DELETE RESTRICT;


--
-- Name: daily_notes daily_notes_plot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.daily_notes
    ADD CONSTRAINT daily_notes_plot_id_fkey FOREIGN KEY (plot_id) REFERENCES public.plots(id) ON DELETE RESTRICT;


--
-- Name: expense_attachments expense_attachments_expense_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_attachments
    ADD CONSTRAINT expense_attachments_expense_id_fkey FOREIGN KEY (expense_id) REFERENCES public.expenses(id) ON DELETE RESTRICT;


--
-- Name: expense_items expense_items_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_items
    ADD CONSTRAINT expense_items_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.expense_categories(id) ON DELETE RESTRICT;


--
-- Name: expense_items expense_items_expense_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_items
    ADD CONSTRAINT expense_items_expense_id_fkey FOREIGN KEY (expense_id) REFERENCES public.expenses(id) ON DELETE RESTRICT;


--
-- Name: expense_items expense_items_material_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expense_items
    ADD CONSTRAINT expense_items_material_id_fkey FOREIGN KEY (material_id) REFERENCES public.materials(id) ON DELETE RESTRICT;


--
-- Name: expenses expenses_party_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expenses
    ADD CONSTRAINT expenses_party_id_fkey FOREIGN KEY (party_id) REFERENCES public.parties(id) ON DELETE RESTRICT;


--
-- Name: expenses expenses_plot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.expenses
    ADD CONSTRAINT expenses_plot_id_fkey FOREIGN KEY (plot_id) REFERENCES public.plots(id) ON DELETE RESTRICT;


--
-- Name: idempotency_keys idempotency_keys_admin_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.idempotency_keys
    ADD CONSTRAINT idempotency_keys_admin_id_fkey FOREIGN KEY (admin_id) REFERENCES public.admin_users(id) ON DELETE RESTRICT;


--
-- Name: labour_entries labour_entries_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entries
    ADD CONSTRAINT labour_entries_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.expense_categories(id) ON DELETE RESTRICT;


--
-- Name: labour_entries labour_entries_expense_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entries
    ADD CONSTRAINT labour_entries_expense_id_fkey FOREIGN KEY (expense_id) REFERENCES public.expenses(id) ON DELETE RESTRICT;


--
-- Name: labour_entry_workers labour_entry_workers_labour_entry_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entry_workers
    ADD CONSTRAINT labour_entry_workers_labour_entry_id_fkey FOREIGN KEY (labour_entry_id) REFERENCES public.labour_entries(id) ON DELETE RESTRICT;


--
-- Name: labour_entry_workers labour_entry_workers_worker_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_entry_workers
    ADD CONSTRAINT labour_entry_workers_worker_id_fkey FOREIGN KEY (worker_id) REFERENCES public.labour_workers(id) ON DELETE RESTRICT;


--
-- Name: labour_workers labour_workers_party_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.labour_workers
    ADD CONSTRAINT labour_workers_party_id_fkey FOREIGN KEY (party_id) REFERENCES public.parties(id) ON DELETE RESTRICT;


--
-- Name: materials materials_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.materials
    ADD CONSTRAINT materials_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.expense_categories(id) ON DELETE RESTRICT;


--
-- Name: party_role_assignments party_role_assignments_party_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.party_role_assignments
    ADD CONSTRAINT party_role_assignments_party_id_fkey FOREIGN KEY (party_id) REFERENCES public.parties(id) ON DELETE RESTRICT;


--
-- Name: payment_allocations payment_allocations_expense_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payment_allocations
    ADD CONSTRAINT payment_allocations_expense_id_fkey FOREIGN KEY (expense_id) REFERENCES public.expenses(id) ON DELETE RESTRICT;


--
-- Name: payment_allocations payment_allocations_payment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payment_allocations
    ADD CONSTRAINT payment_allocations_payment_id_fkey FOREIGN KEY (payment_id) REFERENCES public.payments(id) ON DELETE RESTRICT;


--
-- Name: payments payments_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.financial_accounts(id) ON DELETE RESTRICT;


--
-- Name: payments payments_party_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_party_id_fkey FOREIGN KEY (party_id) REFERENCES public.parties(id) ON DELETE RESTRICT;


--
-- Name: plots plots_customer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.plots
    ADD CONSTRAINT plots_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES public.customers(id) ON DELETE RESTRICT;


--
-- Name: scheduled_payments scheduled_payments_expense_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.scheduled_payments
    ADD CONSTRAINT scheduled_payments_expense_id_fkey FOREIGN KEY (expense_id) REFERENCES public.expenses(id) ON DELETE RESTRICT;


--
-- Name: scheduled_payments scheduled_payments_party_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.scheduled_payments
    ADD CONSTRAINT scheduled_payments_party_id_fkey FOREIGN KEY (party_id) REFERENCES public.parties(id) ON DELETE RESTRICT;


--
-- Name: sync_devices sync_devices_admin_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.sync_devices
    ADD CONSTRAINT sync_devices_admin_id_fkey FOREIGN KEY (admin_id) REFERENCES public.admin_users(id) ON DELETE RESTRICT;


--
-- Name: account_ledger_entries; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.account_ledger_entries ENABLE ROW LEVEL SECURITY;

--
-- Name: account_transactions; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.account_transactions ENABLE ROW LEVEL SECURITY;

--
-- Name: admin_users; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.admin_users ENABLE ROW LEVEL SECURITY;

--
-- Name: admins; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.admins ENABLE ROW LEVEL SECURITY;

--
-- Name: app_settings; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: audit_logs; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

--
-- Name: construction_projects; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.construction_projects ENABLE ROW LEVEL SECURITY;

--
-- Name: construction_schedules; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.construction_schedules ENABLE ROW LEVEL SECURITY;

--
-- Name: customers; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;

--
-- Name: daily_notes; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.daily_notes ENABLE ROW LEVEL SECURITY;

--
-- Name: expense_attachments; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.expense_attachments ENABLE ROW LEVEL SECURITY;

--
-- Name: expense_categories; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.expense_categories ENABLE ROW LEVEL SECURITY;

--
-- Name: expense_items; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.expense_items ENABLE ROW LEVEL SECURITY;

--
-- Name: expenses; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;

--
-- Name: financial_accounts; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.financial_accounts ENABLE ROW LEVEL SECURITY;

--
-- Name: idempotency_keys; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.idempotency_keys ENABLE ROW LEVEL SECURITY;

--
-- Name: labour_entries; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.labour_entries ENABLE ROW LEVEL SECURITY;

--
-- Name: labour_entry_workers; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.labour_entry_workers ENABLE ROW LEVEL SECURITY;

--
-- Name: labour_workers; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.labour_workers ENABLE ROW LEVEL SECURITY;

--
-- Name: materials; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.materials ENABLE ROW LEVEL SECURITY;

--
-- Name: parties; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.parties ENABLE ROW LEVEL SECURITY;

--
-- Name: party_role_assignments; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.party_role_assignments ENABLE ROW LEVEL SECURITY;

--
-- Name: payment_allocations; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.payment_allocations ENABLE ROW LEVEL SECURITY;

--
-- Name: payments; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

--
-- Name: plots; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.plots ENABLE ROW LEVEL SECURITY;

--
-- Name: scheduled_payments; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.scheduled_payments ENABLE ROW LEVEL SECURITY;

--
-- Name: sync_devices; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.sync_devices ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

GRANT USAGE ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;


--
-- Name: FUNCTION current_timestamp_ist(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.current_timestamp_ist() TO anon;
GRANT ALL ON FUNCTION public.current_timestamp_ist() TO authenticated;
GRANT ALL ON FUNCTION public.current_timestamp_ist() TO service_role;


--
-- Name: FUNCTION rls_auto_enable(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.rls_auto_enable() TO anon;
GRANT ALL ON FUNCTION public.rls_auto_enable() TO authenticated;
GRANT ALL ON FUNCTION public.rls_auto_enable() TO service_role;


--
-- Name: FUNCTION set_updated_at(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.set_updated_at() TO anon;
GRANT ALL ON FUNCTION public.set_updated_at() TO authenticated;
GRANT ALL ON FUNCTION public.set_updated_at() TO service_role;


--
-- Name: TABLE account_ledger_entries; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.account_ledger_entries TO anon;
GRANT ALL ON TABLE public.account_ledger_entries TO authenticated;
GRANT ALL ON TABLE public.account_ledger_entries TO service_role;


--
-- Name: TABLE account_transactions; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.account_transactions TO anon;
GRANT ALL ON TABLE public.account_transactions TO authenticated;
GRANT ALL ON TABLE public.account_transactions TO service_role;


--
-- Name: TABLE admin_users; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.admin_users TO anon;
GRANT ALL ON TABLE public.admin_users TO authenticated;
GRANT ALL ON TABLE public.admin_users TO service_role;


--
-- Name: TABLE admins; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.admins TO anon;
GRANT ALL ON TABLE public.admins TO authenticated;
GRANT ALL ON TABLE public.admins TO service_role;


--
-- Name: SEQUENCE admins_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.admins_id_seq TO anon;
GRANT ALL ON SEQUENCE public.admins_id_seq TO authenticated;
GRANT ALL ON SEQUENCE public.admins_id_seq TO service_role;


--
-- Name: TABLE app_settings; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.app_settings TO anon;
GRANT ALL ON TABLE public.app_settings TO authenticated;
GRANT ALL ON TABLE public.app_settings TO service_role;


--
-- Name: TABLE audit_logs; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.audit_logs TO anon;
GRANT ALL ON TABLE public.audit_logs TO authenticated;
GRANT ALL ON TABLE public.audit_logs TO service_role;


--
-- Name: TABLE construction_projects; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.construction_projects TO anon;
GRANT ALL ON TABLE public.construction_projects TO authenticated;
GRANT ALL ON TABLE public.construction_projects TO service_role;


--
-- Name: TABLE construction_schedules; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.construction_schedules TO anon;
GRANT ALL ON TABLE public.construction_schedules TO authenticated;
GRANT ALL ON TABLE public.construction_schedules TO service_role;


--
-- Name: TABLE customers; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.customers TO anon;
GRANT ALL ON TABLE public.customers TO authenticated;
GRANT ALL ON TABLE public.customers TO service_role;


--
-- Name: TABLE daily_notes; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.daily_notes TO anon;
GRANT ALL ON TABLE public.daily_notes TO authenticated;
GRANT ALL ON TABLE public.daily_notes TO service_role;


--
-- Name: TABLE expense_attachments; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.expense_attachments TO anon;
GRANT ALL ON TABLE public.expense_attachments TO authenticated;
GRANT ALL ON TABLE public.expense_attachments TO service_role;


--
-- Name: TABLE expense_categories; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.expense_categories TO anon;
GRANT ALL ON TABLE public.expense_categories TO authenticated;
GRANT ALL ON TABLE public.expense_categories TO service_role;


--
-- Name: TABLE expense_items; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.expense_items TO anon;
GRANT ALL ON TABLE public.expense_items TO authenticated;
GRANT ALL ON TABLE public.expense_items TO service_role;


--
-- Name: TABLE expenses; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.expenses TO anon;
GRANT ALL ON TABLE public.expenses TO authenticated;
GRANT ALL ON TABLE public.expenses TO service_role;


--
-- Name: TABLE financial_accounts; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.financial_accounts TO anon;
GRANT ALL ON TABLE public.financial_accounts TO authenticated;
GRANT ALL ON TABLE public.financial_accounts TO service_role;


--
-- Name: TABLE idempotency_keys; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.idempotency_keys TO anon;
GRANT ALL ON TABLE public.idempotency_keys TO authenticated;
GRANT ALL ON TABLE public.idempotency_keys TO service_role;


--
-- Name: TABLE labour_entries; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.labour_entries TO anon;
GRANT ALL ON TABLE public.labour_entries TO authenticated;
GRANT ALL ON TABLE public.labour_entries TO service_role;


--
-- Name: TABLE labour_entry_workers; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.labour_entry_workers TO anon;
GRANT ALL ON TABLE public.labour_entry_workers TO authenticated;
GRANT ALL ON TABLE public.labour_entry_workers TO service_role;


--
-- Name: TABLE labour_workers; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.labour_workers TO anon;
GRANT ALL ON TABLE public.labour_workers TO authenticated;
GRANT ALL ON TABLE public.labour_workers TO service_role;


--
-- Name: TABLE materials; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.materials TO anon;
GRANT ALL ON TABLE public.materials TO authenticated;
GRANT ALL ON TABLE public.materials TO service_role;


--
-- Name: TABLE parties; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.parties TO anon;
GRANT ALL ON TABLE public.parties TO authenticated;
GRANT ALL ON TABLE public.parties TO service_role;


--
-- Name: TABLE party_role_assignments; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.party_role_assignments TO anon;
GRANT ALL ON TABLE public.party_role_assignments TO authenticated;
GRANT ALL ON TABLE public.party_role_assignments TO service_role;


--
-- Name: TABLE payment_allocations; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.payment_allocations TO anon;
GRANT ALL ON TABLE public.payment_allocations TO authenticated;
GRANT ALL ON TABLE public.payment_allocations TO service_role;


--
-- Name: TABLE payments; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.payments TO anon;
GRANT ALL ON TABLE public.payments TO authenticated;
GRANT ALL ON TABLE public.payments TO service_role;


--
-- Name: TABLE plots; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.plots TO anon;
GRANT ALL ON TABLE public.plots TO authenticated;
GRANT ALL ON TABLE public.plots TO service_role;


--
-- Name: TABLE scheduled_payments; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.scheduled_payments TO anon;
GRANT ALL ON TABLE public.scheduled_payments TO authenticated;
GRANT ALL ON TABLE public.scheduled_payments TO service_role;


--
-- Name: TABLE sync_devices; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.sync_devices TO anon;
GRANT ALL ON TABLE public.sync_devices TO authenticated;
GRANT ALL ON TABLE public.sync_devices TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: supabase_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: supabase_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON FUNCTIONS TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: supabase_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public GRANT ALL ON TABLES TO service_role;


--
-- PostgreSQL database dump complete
--



--
-- Database-level objects that "pg_dump -n public" leaves out
--

-- Extensions installed on the live database: pgcrypto, uuid-ossp, pg_stat_statements, supabase_vault.

-- Turns on row level security for every new table in "public".
CREATE EVENT TRIGGER ensure_rls ON ddl_command_end
   EXECUTE FUNCTION public.rls_auto_enable();
