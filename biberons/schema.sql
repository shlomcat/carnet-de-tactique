-- Carnet de biberons. À exécuter une fois dans Supabase.
-- Les tables sont dans un schéma non exposé : on n'y accède que par les trois fonctions, avec le code du carnet.
create schema if not exists biberons;
revoke all on schema biberons from public;
create table if not exists biberons.carnets(
  id bigint generated always as identity primary key,
  code_hash text not null unique);
create table if not exists biberons.prises(
  id uuid primary key,
  carnet bigint not null references biberons.carnets on delete cascade,
  at bigint not null,
  ml int not null check (ml between 1 and 500),
  par text not null default '' check (length(par) <= 40),
  note text not null default '' check (length(note) <= 140));
create index if not exists prises_carnet_at on biberons.prises(carnet, at desc);
alter table biberons.carnets enable row level security;
alter table biberons.prises enable row level security;

create or replace function biberons.ouvrir(p_code text) returns bigint
language plpgsql stable security definer set search_path = '' as $$
declare v bigint;
begin
  select id into v from biberons.carnets
   where code_hash = encode(sha256(convert_to(p_code, 'UTF8')), 'hex');
  if v is null then raise exception 'code_invalide' using errcode = 'P0001'; end if;
  return v;
end $$;

create or replace function public.bib_liste(p_code text, p_max int default 150)
returns table(id uuid, at bigint, ml int, par text, note text)
language plpgsql stable security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  return query select p.id, p.at, p.ml, p.par, p.note from biberons.prises p
    where p.carnet = v order by p.at desc limit least(greatest(p_max, 1), 1000);
end $$;

create or replace function public.bib_poser(p_code text, p_id uuid, p_at bigint, p_ml int, p_par text, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  insert into biberons.prises as p values (p_id, v, p_at, p_ml, coalesce(p_par, ''), coalesce(p_note, ''))
  on conflict (id) do update set at = excluded.at, ml = excluded.ml, par = excluded.par, note = excluded.note
    where p.carnet = v;
end $$;

create or replace function public.bib_retirer(p_code text, p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  delete from biberons.prises p where p.id = p_id and p.carnet = v;
end $$;

revoke all on function biberons.ouvrir(text) from public;
revoke all on function public.bib_liste(text, int), public.bib_poser(text, uuid, bigint, int, text, text), public.bib_retirer(text, uuid) from public, authenticated;
grant execute on function public.bib_liste(text, int), public.bib_poser(text, uuid, bigint, int, text, text), public.bib_retirer(text, uuid) to anon;
