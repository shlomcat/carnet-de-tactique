-- Carnet de biberons des amis. Tables et fonctions indépendantes du dossier biberons/.
create schema if not exists biberons_amis;
revoke all on schema biberons_amis from public;
create table if not exists biberons_amis.carnets(
  id bigint generated always as identity primary key,
  code_hash text not null unique,
  repere int not null default 180 check (repere between 0 and 720),
  prenom text check (length(prenom) <= 40),
  ne date);
create table if not exists biberons_amis.prises(
  id uuid primary key,
  carnet bigint not null references biberons_amis.carnets on delete cascade,
  at bigint not null,
  ml int not null check (ml between 1 and 500),
  par text not null default '' check (length(par) <= 40),
  note text not null default '' check (length(note) <= 140));
create index if not exists prises_carnet_at on biberons_amis.prises(carnet, at desc);
create table if not exists biberons_amis.soins(
  carnet bigint not null references biberons_amis.carnets on delete cascade,
  jour date not null,
  soin text not null check (soin in ('vitd', 'probio')),
  at bigint not null,
  par text not null default '' check (length(par) <= 40),
  primary key (carnet, jour, soin));
create table if not exists biberons_amis.etapes(
  carnet bigint not null references biberons_amis.carnets on delete cascade,
  etape text not null check (etape ~ '^[a-z0-9]{1,8}$'),
  primary key (carnet, etape));
alter table biberons_amis.carnets enable row level security;
alter table biberons_amis.prises enable row level security;
alter table biberons_amis.soins enable row level security;
alter table biberons_amis.etapes enable row level security;

create or replace function biberons_amis.ouvrir(p_code text) returns bigint
language plpgsql stable security definer set search_path = '' as $$
declare v bigint;
begin
  select id into v from biberons_amis.carnets
   where code_hash = encode(sha256(convert_to(p_code, 'UTF8')), 'hex');
  if v is null then raise exception 'code_invalide' using errcode = 'P0001'; end if;
  return v;
end $$;

create or replace function public.amis_etat(p_code text, p_max int default 300) returns json
language plpgsql stable security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  return json_build_object(
    'repere', (select c.repere from biberons_amis.carnets c where c.id = v),
    'bebe', (select json_build_object('prenom', coalesce(c.prenom, 'Bébé'), 'ne', c.ne) from biberons_amis.carnets c where c.id = v and c.ne is not null),
    'etapes', (select coalesce(json_agg(e.etape order by e.etape), '[]') from biberons_amis.etapes e where e.carnet = v),
    'prises', (select coalesce(json_agg(x order by x.at desc), '[]') from (
      select p.id, p.at, p.ml, p.par as by, p.note from biberons_amis.prises p
      where p.carnet = v order by p.at desc limit least(greatest(p_max, 1), 1000)) x),
    'soins', (select coalesce(json_agg(y), '[]') from (
      select s.jour, s.soin, s.at, s.par as by from biberons_amis.soins s
      where s.carnet = v order by s.jour desc limit 80) y));
end $$;

create or replace function public.amis_poser(p_code text, p_id uuid, p_at bigint, p_ml int, p_par text, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  insert into biberons_amis.prises as p values (p_id, v, p_at, p_ml, coalesce(p_par, ''), coalesce(p_note, ''))
  on conflict (id) do update set at = excluded.at, ml = excluded.ml, par = excluded.par, note = excluded.note
    where p.carnet = v;
end $$;

create or replace function public.amis_retirer(p_code text, p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  delete from biberons_amis.prises p where p.id = p_id and p.carnet = v;
end $$;

create or replace function public.amis_soin(p_code text, p_jour date, p_soin text, p_at bigint, p_par text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  insert into biberons_amis.soins values (v, p_jour, p_soin, p_at, coalesce(p_par, '')) on conflict do nothing;
  return found;
end $$;

create or replace function public.amis_soin_retirer(p_code text, p_jour date, p_soin text)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  delete from biberons_amis.soins s where s.carnet = v and s.jour = p_jour and s.soin = p_soin;
end $$;

create or replace function public.amis_repere(p_code text, p_minutes int)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  update biberons_amis.carnets c set repere = p_minutes where c.id = v;
end $$;

create or replace function public.amis_etape(p_code text, p_etape text, p_fait boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  if p_fait then insert into biberons_amis.etapes values (v, p_etape) on conflict do nothing;
  else delete from biberons_amis.etapes e where e.carnet = v and e.etape = p_etape; end if;
end $$;

create or replace function public.amis_bebe(p_code text, p_prenom text, p_ne date)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  if p_ne is null or p_ne > current_date + 1 or p_ne < current_date - 1500 then
    raise exception 'date_invalide' using errcode = 'P0001';
  end if;
  update biberons_amis.carnets c set prenom = nullif(left(trim(p_prenom), 40), ''), ne = p_ne where c.id = v;
end $$;

revoke all on function biberons_amis.ouvrir(text) from public;
revoke all on function public.amis_etat(text, int), public.amis_poser(text, uuid, bigint, int, text, text), public.amis_retirer(text, uuid), public.amis_soin(text, date, text, bigint, text), public.amis_soin_retirer(text, date, text), public.amis_repere(text, int), public.amis_etape(text, text, boolean), public.amis_bebe(text, text, date) from public, authenticated;
grant execute on function public.amis_etat(text, int), public.amis_poser(text, uuid, bigint, int, text, text), public.amis_retirer(text, uuid), public.amis_soin(text, date, text, bigint, text), public.amis_soin_retirer(text, date, text), public.amis_repere(text, int), public.amis_etape(text, text, boolean), public.amis_bebe(text, text, date) to anon;

-- Version 2 : pipettes (demi-millilitres), prénom et initiales affichés sur l'accueil.
-- Le prénom et les initiales se renseignent dans Supabase, jamais dans ce dépôt.
alter table biberons_amis.carnets add column if not exists initiales text check (length(initiales) <= 3);
alter table biberons_amis.prises add column if not exists type text not null default 'bib' check (type in ('bib', 'pip'));
alter table biberons_amis.prises alter column ml type numeric(5,1);
alter table biberons_amis.prises drop constraint if exists prises_ml_check;
alter table biberons_amis.prises add constraint prises_ml_check check (ml between 0.5 and 500);

create or replace function public.amis_etat(p_code text, p_max int default 300) returns json
language plpgsql stable security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  return json_build_object(
    'repere', (select c.repere from biberons_amis.carnets c where c.id = v),
    'bebe', (select json_build_object('prenom', c.prenom, 'initiales', c.initiales, 'ne', c.ne) from biberons_amis.carnets c where c.id = v and (c.prenom is not null or c.ne is not null)),
    'etapes', (select coalesce(json_agg(e.etape order by e.etape), '[]') from biberons_amis.etapes e where e.carnet = v),
    'prises', (select coalesce(json_agg(x order by x.at desc), '[]') from (
      select p.id, p.type, p.at, p.ml::float8 as ml, p.par as by, p.note from biberons_amis.prises p
      where p.carnet = v order by p.at desc limit least(greatest(p_max, 1), 1000)) x),
    'soins', (select coalesce(json_agg(y), '[]') from (
      select s.jour, s.soin, s.at, s.par as by from biberons_amis.soins s
      where s.carnet = v order by s.jour desc limit 80) y));
end $$;

drop function if exists public.amis_poser(text, uuid, bigint, int, text, text);
create or replace function public.amis_poser(p_code text, p_id uuid, p_at bigint, p_ml numeric, p_par text, p_note text, p_type text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code);
begin
  insert into biberons_amis.prises as p (id, carnet, at, ml, par, note, type)
  values (p_id, v, p_at, p_ml, coalesce(p_par, ''), coalesce(p_note, ''), coalesce(p_type, 'bib'))
  on conflict (id) do update set at = excluded.at, ml = excluded.ml, par = excluded.par, note = excluded.note, type = coalesce(p_type, p.type)
    where p.carnet = v;
end $$;

create or replace function public.amis_bebe(p_code text, p_prenom text, p_ne date)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons_amis.ouvrir(p_code); n text := nullif(left(trim(p_prenom), 40), '');
begin
  if p_ne is null or p_ne > current_date + 1 or p_ne < current_date - 1500 then
    raise exception 'date_invalide' using errcode = 'P0001';
  end if;
  update biberons_amis.carnets c set initiales = case when c.prenom = n then c.initiales end, prenom = n, ne = p_ne where c.id = v;
end $$;

revoke all on function public.amis_poser(text, uuid, bigint, numeric, text, text, text) from public, authenticated;
grant execute on function public.amis_poser(text, uuid, bigint, numeric, text, text, text) to anon;
