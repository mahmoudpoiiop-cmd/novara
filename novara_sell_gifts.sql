-- ===== نوفارا: الهدايا المتنوعة + بيع العملات للمالك =====
-- شغّله مرة وحدة بـ Supabase -> SQL Editor

-- 1) الهدايا
create table if not exists public.gift_types(
  id serial primary key,
  emoji text not null,
  name text not null,
  price int not null check (price > 0),
  active boolean not null default true,
  sort int not null default 0
);
alter table public.gift_types enable row level security;
drop policy if exists gift_types_read on public.gift_types;
create policy gift_types_read on public.gift_types for select to authenticated using (true);
insert into public.gift_types(emoji,name,price,sort)
select * from (values
 ('🌹','وردة',1,1),('☕','قهوة',2,2),('🎁','هدية',5,3),('👑','تاج',10,4),
 ('💎','ألماس',25,5),('🚀','صاروخ',50,6),('🏰','قصر',100,7)
) v(emoji,name,price,sort)
where not exists (select 1 from public.gift_types);

create or replace function public.gift_send(pid uuid, gid int)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare a uuid; g public.gift_types; bal int;
begin
  if auth.uid() is null then raise exception 'auth'; end if;
  select user_id into a from public.posts where id=pid;
  if a is null or a=auth.uid() then raise exception 'invalid'; end if;
  select * into g from public.gift_types where id=gid and active;
  if g.id is null then raise exception 'invalid gift'; end if;
  insert into public.wallets(user_id) values(auth.uid()) on conflict do nothing;
  insert into public.wallets(user_id) values(a) on conflict do nothing;
  update public.wallets set coins=coins-g.price where user_id=auth.uid() and coins>=g.price returning coins into bal;
  if bal is null then raise exception 'no coins'; end if;
  update public.wallets set coins=coins+g.price where user_id=a;
  begin
    insert into public.coin_log(user_id,amount,kind,note) values(auth.uid(),-g.price,'gift_out',pid::text),(a,g.price,'gift_in',pid::text);
  exception when others then null; end;
  begin
    insert into public.notifications(user_id,actor_id,type,post_id,body) values(a,auth.uid(),'gift',pid,g.emoji||' '||g.name);
  exception when others then null; end;
  return bal;
end $$;

-- 2) طريقة استلام المستخدم (خاصة فيه فقط)
create table if not exists public.payout_info(
  user_id uuid primary key references auth.users(id) on delete cascade,
  method text, account text, updated_at timestamptz default now()
);
alter table public.payout_info enable row level security;
drop policy if exists payout_own on public.payout_info;
create policy payout_own on public.payout_info for all to authenticated
  using (user_id=auth.uid()) with check (user_id=auth.uid());

-- 3) طلبات بيع العملات للمالك
create table if not exists public.coin_sells(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  coins int not null check (coins > 0),
  method text, account text, proof_url text,
  status text not null default 'pending',
  note text,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
alter table public.coin_sells enable row level security;
drop policy if exists coin_sells_read on public.coin_sells;
create policy coin_sells_read on public.coin_sells for select to authenticated
  using (user_id=auth.uid() or exists(select 1 from public.profiles where id=auth.uid() and is_admin));

create or replace function public.sell_create(amt int, pmethod text, paccount text, proof text)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare bal int; sid uuid;
begin
  if auth.uid() is null then raise exception 'auth'; end if;
  if exists(select 1 from public.profiles where id=auth.uid() and is_banned) then raise exception 'banned'; end if;
  if amt is null or amt < 10 then raise exception 'min 10'; end if;
  if coalesce(trim(pmethod),'')='' or coalesce(trim(paccount),'')='' then raise exception 'payout required'; end if;
  if coalesce(trim(proof),'')='' then raise exception 'proof required'; end if;
  if (select count(*) from public.coin_sells where user_id=auth.uid() and status='pending') >= 3 then raise exception 'too many'; end if;
  insert into public.wallets(user_id) values(auth.uid()) on conflict do nothing;
  update public.wallets set coins=coins-amt where user_id=auth.uid() and coins>=amt returning coins into bal;
  if bal is null then raise exception 'no coins'; end if;
  insert into public.coin_sells(user_id,coins,method,account,proof_url)
    values(auth.uid(),amt,left(pmethod,80),left(paccount,200),proof) returning id into sid;
  begin insert into public.coin_log(user_id,amount,kind,note) values(auth.uid(),-amt,'sell_hold',sid::text); exception when others then null; end;
  begin insert into public.notifications(user_id,actor_id,type) select id,auth.uid(),'sell_new' from public.profiles where is_admin; exception when others then null; end;
  return bal;
end $$;

create or replace function public.sell_cancel(sid uuid)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare s public.coin_sells; bal int;
begin
  if auth.uid() is null then raise exception 'auth'; end if;
  select * into s from public.coin_sells where id=sid and user_id=auth.uid() for update;
  if s.id is null or s.status<>'pending' then raise exception 'already decided'; end if;
  update public.wallets set coins=coins+s.coins where user_id=auth.uid() returning coins into bal;
  update public.coin_sells set status='cancelled', decided_at=now() where id=sid;
  begin insert into public.coin_log(user_id,amount,kind,note) values(auth.uid(),s.coins,'sell_refund',sid::text); exception when others then null; end;
  return bal;
end $$;

create or replace function public.admin_sell_decide(sid uuid, approve boolean, snote text default null)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare s public.coin_sells; bal int := 0;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and is_admin) then raise exception 'forbidden'; end if;
  select * into s from public.coin_sells where id=sid for update;
  if s.id is null or s.status<>'pending' then raise exception 'already decided'; end if;
  if not approve then
    update public.wallets set coins=coins+s.coins where user_id=s.user_id returning coins into bal;
    begin insert into public.coin_log(user_id,amount,kind,note) values(s.user_id,s.coins,'sell_refund',sid::text); exception when others then null; end;
  end if;
  update public.coin_sells set status=case when approve then 'approved' else 'rejected' end, decided_at=now(), note=snote where id=sid;
  begin insert into public.notifications(user_id,actor_id,type,body) values(s.user_id,auth.uid(),'sell',case when approve then 'approved' else 'rejected' end); exception when others then null; end;
  return bal;
end $$;

-- صلاحيات التنفيذ: للمسجّلين فقط
revoke execute on function public.gift_send(uuid,int) from public, anon;
revoke execute on function public.sell_create(int,text,text,text) from public, anon;
revoke execute on function public.sell_cancel(uuid) from public, anon;
revoke execute on function public.admin_sell_decide(uuid,boolean,text) from public, anon;
grant execute on function public.gift_send(uuid,int) to authenticated;
grant execute on function public.sell_create(int,text,text,text) to authenticated;
grant execute on function public.sell_cancel(uuid) to authenticated;
grant execute on function public.admin_sell_decide(uuid,boolean,text) to authenticated;
