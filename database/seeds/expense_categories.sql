-- The 16 expense categories RD Construction starts with. Run once in the Supabase SQL Editor, the whole script at once.
-- Data only: no tables or rules change. Safe to run again: a name that already exists (in any capitals) is skipped.
-- Categories belong to the business, not to a plot, so they are offered on every plot, including plots added later.
-- Expected result: renamed = names fixed to the exact spelling, added = the number missing before (16 on an empty list), total = every category now.
begin;
set local lock_timeout = '5s';

with wanted(name, category_type, display_order) as (
  values
    ('Labour', 'labour', 1),
    ('Rod', 'material', 2),
    ('Msand', 'material', 3),
    ('Stone (Jalli)', 'material', 4),
    ('Cement', 'material', 5),
    ('Brick', 'material', 6),
    ('Electricals', 'material', 7),
    ('Plumbing', 'material', 8),
    ('Paints', 'material', 9),
    ('Tiles', 'material', 10),
    ('Extra Work', 'other', 11),
    ('Wood', 'material', 12),
    ('Carpenter Lbr', 'labour', 13),
    ('Electrical Lbr', 'labour', 14),
    ('Plumbing Lbr', 'labour', 15),
    ('Painting Lbr', 'labour', 16)
),
renamed as (
  update public.expense_categories c set name = w.name
  from wanted w
  where lower(c.name) = lower(w.name) and c.name <> w.name
  returning 1
),
added as (
  insert into public.expense_categories (name, category_type, display_order, is_system, is_active)
  select w.name, w.category_type, w.display_order, true, true
  from wanted w
  where not exists (select 1 from public.expense_categories c where lower(c.name) = lower(w.name))
  returning 1
)
select (select count(*) from added) as added, (select count(*) from renamed) as renamed, (select count(*) from public.expense_categories) as total;

commit;
