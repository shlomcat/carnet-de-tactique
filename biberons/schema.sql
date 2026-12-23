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

-- Version 2 : soins du jour (vitamine D, probiotique) et repère du prochain biberon.
alter table biberons.carnets add column if not exists repere int not null default 180 check (repere between 0 and 720);
create table if not exists biberons.soins(
  carnet bigint not null references biberons.carnets on delete cascade,
  jour date not null,
  soin text not null check (soin in ('vitd', 'probio')),
  at bigint not null,
  par text not null default '' check (length(par) <= 40),
  primary key (carnet, jour, soin));
alter table biberons.soins enable row level security;

create or replace function public.bib_etat(p_code text, p_max int default 300) returns json
language plpgsql stable security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  return json_build_object(
    'repere', (select c.repere from biberons.carnets c where c.id = v),
    'prises', (select coalesce(json_agg(x order by x.at desc), '[]') from (
      select p.id, p.at, p.ml, p.par as by, p.note from biberons.prises p
      where p.carnet = v order by p.at desc limit least(greatest(p_max, 1), 1000)) x),
    'soins', (select coalesce(json_agg(y), '[]') from (
      select s.jour, s.soin, s.at, s.par as by from biberons.soins s
      where s.carnet = v order by s.jour desc limit 80) y));
end $$;

-- Si les deux parents notent le même soin, la première saisie est gardée et la fonction répond false.
create or replace function public.bib_soin(p_code text, p_jour date, p_soin text, p_at bigint, p_par text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  insert into biberons.soins values (v, p_jour, p_soin, p_at, coalesce(p_par, '')) on conflict do nothing;
  return found;
end $$;

create or replace function public.bib_soin_retirer(p_code text, p_jour date, p_soin text)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  delete from biberons.soins s where s.carnet = v and s.jour = p_jour and s.soin = p_soin;
end $$;

create or replace function public.bib_repere(p_code text, p_minutes int)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  update biberons.carnets c set repere = p_minutes where c.id = v;
end $$;

revoke all on function public.bib_etat(text, int), public.bib_soin(text, date, text, bigint, text), public.bib_soin_retirer(text, date, text), public.bib_repere(text, int) from public, authenticated;
grant execute on function public.bib_etat(text, int), public.bib_soin(text, date, text, bigint, text), public.bib_soin_retirer(text, date, text), public.bib_repere(text, int) to anon;

-- Version 3 : étapes de suivi (examens et vaccins) à partir de la date de naissance.
-- Le prénom et la date se renseignent dans Supabase, jamais dans ce dépôt :
--   update biberons.carnets set prenom = '…', ne = 'AAAA-MM-JJ' where id = …;
alter table biberons.carnets add column if not exists prenom text check (length(prenom) <= 40);
alter table biberons.carnets add column if not exists ne date;
create table if not exists biberons.etapes(
  carnet bigint not null references biberons.carnets on delete cascade,
  etape text not null check (etape ~ '^[a-z0-9]{1,8}$'),
  primary key (carnet, etape));
alter table biberons.etapes enable row level security;

create or replace function public.bib_etat(p_code text, p_max int default 300) returns json
language plpgsql stable security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  return json_build_object(
    'repere', (select c.repere from biberons.carnets c where c.id = v),
    'bebe', (select json_build_object('prenom', coalesce(c.prenom, 'Bébé'), 'ne', c.ne) from biberons.carnets c where c.id = v and c.ne is not null),
    'etapes', (select coalesce(json_agg(e.etape order by e.etape), '[]') from biberons.etapes e where e.carnet = v),
    'prises', (select coalesce(json_agg(x order by x.at desc), '[]') from (
      select p.id, p.at, p.ml, p.par as by, p.note from biberons.prises p
      where p.carnet = v order by p.at desc limit least(greatest(p_max, 1), 1000)) x),
    'soins', (select coalesce(json_agg(y), '[]') from (
      select s.jour, s.soin, s.at, s.par as by from biberons.soins s
      where s.carnet = v order by s.jour desc limit 80) y));
end $$;

create or replace function public.bib_etape(p_code text, p_etape text, p_fait boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v bigint := biberons.ouvrir(p_code);
begin
  if p_fait then insert into biberons.etapes values (v, p_etape) on conflict do nothing;
  else delete from biberons.etapes e where e.carnet = v and e.etape = p_etape; end if;
end $$;

revoke all on function public.bib_etape(text, text, boolean) from public, authenticated;
grant execute on function public.bib_etape(text, text, boolean) to anon;
