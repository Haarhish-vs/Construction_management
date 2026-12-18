-- Feature 11: schedules and reminders. A new table holds the admin's own tasks, site visits, inspections and
-- construction activities, with an optional plot, a date and time, a priority and a daily, weekly or monthly repeat.
-- construction_schedules stays what it is (the construction stages of a project); scheduled_payments stays the
-- supplier due-date reminders. Nothing here touches money: a schedule never pays, posts or changes any financial record.
--
-- Times are the wall clock in India (Asia/Kolkata): due_date and due_time are stored as typed, with no time zone.
-- A repeating schedule is ONE row. Completing it moves due_date to the next time it falls due (and remembers the day
-- it was last done in last_completed_on), so no copy of the schedule is ever created.

create table public.schedules (
  id                     uuid primary key default gen_random_uuid(),
  plot_id                uuid references public.plots(id) on delete restrict,
  kind                   text not null default 'task'
                           check (kind in ('construction_activity', 'site_visit', 'inspection', 'task')),
  title                  text not null check (length(btrim(title)) > 0),
  description            text,
  due_date               date not null,
  due_time               time,
  priority               text not null default 'normal' check (priority in ('low', 'normal', 'high')),
  status                 text not null default 'pending' check (status in ('pending', 'completed', 'cancelled')),
  recurrence             text not null default 'none' check (recurrence in ('none', 'daily', 'weekly', 'monthly')),
  recurrence_until       date,
  recurrence_day         smallint check (recurrence_day between 1 and 31),
  remind_before_minutes  integer not null default 0 check (remind_before_minutes between 0 and 10080),
  last_completed_on      date,
  completed_at           timestamptz,
  cancelled_at           timestamptz,
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now(),
  -- A repeat has an end that is not before the start, and a monthly one remembers its day of the month.
  constraint schedules_repeat_end check (recurrence_until is null or recurrence_until >= due_date),
  constraint schedules_no_repeat_fields check (recurrence <> 'none' or (recurrence_until is null and recurrence_day is null)),
  constraint schedules_monthly_day check ((recurrence = 'monthly') = (recurrence_day is not null)),
  constraint schedules_completed_at check ((status = 'completed') = (completed_at is not null)),
  constraint schedules_cancelled_at check ((status = 'cancelled') = (cancelled_at is not null))
);

create index idx_schedules_due on public.schedules (due_date, due_time);
create index idx_schedules_plot on public.schedules (plot_id);
create index idx_schedules_status on public.schedules (status);

create trigger trg_schedules_updated_at before update on public.schedules
  for each row execute function public.set_updated_at();

-- Only the backend (the table owner) reads or writes schedules.
alter table public.schedules enable row level security;
revoke all on table public.schedules from anon, authenticated;
