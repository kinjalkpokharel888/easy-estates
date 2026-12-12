001 core schema
 · SQL

create type user_role as enum ('buyer','owner','agent','agency_admin');
create type listing_purpose as enum ('sale','rent');
create type property_type as enum ('house','land','apartment','flat','room','commercial');
create type listing_status as enum ('draft','published','sold','rented');

create table agencies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  phone text,
  role user_role not null default 'buyer',
  agency_id uuid references agencies(id),
  created_at timestamptz not null default now()
);

create table listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references profiles(id) on delete cascade,
  title text not null,
  description text,
  purpose listing_purpose not null,
  type property_type not null,
  price_npr numeric(14,2) not null check (price_npr > 0),
  district text not null,
  area text not null,
  bedrooms int check (bedrooms >= 0),
  land_area_sqft numeric check (land_area_sqft > 0),
  latitude double precision check (latitude between -90 and 90),
  longitude double precision check (longitude between -180 and 180),
  status listing_status not null default 'draft',
  trust_score int not null default 50 check (trust_score between 0 and 100),
  created_at timestamptz not null default now()
);
create index listings_search on listings (status, purpose, type, district, price_npr);

create table listing_photos (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references listings(id) on delete cascade,
  storage_path text not null,
  phash bit(64),
  created_at timestamptz not null default now()
);

-- Create a profile on sign-up. Users cannot make themselves agents.
create function handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    case when new.raw_user_meta_data->>'role' = 'owner'
         then 'owner'::public.user_role else 'buyer'::public.user_role end
  );
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

-- Security: who can read and write what
alter table agencies enable row level security;
alter table profiles enable row level security;
alter table listings enable row level security;
alter table listing_photos enable row level security;

revoke all on agencies, profiles, listings, listing_photos from anon, authenticated;
grant all on agencies, profiles, listings, listing_photos to service_role;

grant select on agencies, listings, listing_photos to anon, authenticated;
grant select on profiles to authenticated;
grant update (full_name, phone) on profiles to authenticated;
-- trust_score and phash are set only by the server
grant insert (owner_id,title,description,purpose,type,price_npr,district,area,
  bedrooms,land_area_sqft,latitude,longitude,status) on listings to authenticated;
grant update (title,description,purpose,type,price_npr,district,area,
  bedrooms,land_area_sqft,latitude,longitude,status) on listings to authenticated;
grant delete on listings, listing_photos to authenticated;
grant insert (listing_id, storage_path) on listing_photos to authenticated;

create policy "read agencies" on agencies for select using (true);
create policy "read own profile" on profiles for select using (id = auth.uid());
create policy "edit own profile" on profiles for update using (id = auth.uid());

create policy "read listings" on listings for select
  using (status <> 'draft' or owner_id = auth.uid());
create policy "add own listing" on listings for insert with check (
  owner_id = auth.uid() and exists (
    select 1 from profiles where id = auth.uid() and role <> 'buyer'));
create policy "edit own listing" on listings for update using (owner_id = auth.uid());
create policy "delete own listing" on listings for delete using (owner_id = auth.uid());

create policy "read photos" on listing_photos for select using (
  exists (select 1 from listings l where l.id = listing_id));
create policy "add own photos" on listing_photos for insert with check (
  exists (select 1 from listings l where l.id = listing_id and l.owner_id = auth.uid()));
create policy "delete own photos" on listing_photos for delete using (
  exists (select 1 from listings l where l.id = listing_id and l.owner_id = auth.uid()));