-- STARGATE Data Vault v0.1
create extension if not exists pgcrypto;
create extension if not exists postgis;

create schema if not exists registry;
create schema if not exists ingestion;
create schema if not exists raw_meta;
create schema if not exists staging;
create schema if not exists mart;
create schema if not exists compliance;

create table if not exists registry.data_sources (
  id uuid primary key default gen_random_uuid(),
  source_code text unique not null,
  source_name text not null,
  provider text not null,
  source_url text,
  api_base_url text,
  collection_method text not null check (collection_method in ('OPEN_API','FILE','WEB','MANUAL')),
  risk_level text not null default 'GREEN' check (risk_level in ('GREEN','YELLOW','RED')),
  license_name text,
  commercial_use_allowed boolean not null default false,
  redistribution_allowed boolean not null default false,
  contains_personal_data boolean not null default false,
  update_frequency text,
  review_status text not null default 'PENDING' check (review_status in ('PENDING','REVIEWED','APPROVED','BLOCKED')),
  last_terms_checked_at timestamptz,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists ingestion.collection_runs (
  id uuid primary key default gen_random_uuid(),
  source_id uuid references registry.data_sources(id),
  source_code text not null,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status text not null default 'RUNNING' check (status in ('RUNNING','SUCCESS','PARTIAL','FAILED','BLOCKED')),
  received_records bigint not null default 0,
  error_count integer not null default 0,
  error_message text,
  metadata jsonb not null default '{}'::jsonb
);
create index if not exists collection_runs_source_started_idx on ingestion.collection_runs(source_code, started_at desc);

create table if not exists raw_meta.objects (
  id uuid primary key default gen_random_uuid(),
  source_code text not null,
  collection_run_id uuid references ingestion.collection_runs(id) on delete set null,
  storage_bucket text not null,
  storage_path text not null,
  content_hash text not null,
  content_type text,
  record_count bigint,
  collected_at timestamptz not null default now(),
  retention_until timestamptz,
  unique(source_code, content_hash)
);

create table if not exists compliance.source_terms_snapshots (
  id uuid primary key default gen_random_uuid(),
  source_code text not null,
  terms_url text,
  robots_url text,
  terms_content_hash text,
  robots_content_hash text,
  decision text not null default 'REVIEW' check (decision in ('ALLOW','REVIEW','BLOCK')),
  notes text,
  captured_at timestamptz not null default now()
);

create table if not exists staging.academies (
  academy_key text primary key,
  office_code text,
  office_name text,
  admin_zone_name text,
  academy_name text not null,
  academy_type text,
  registration_status text,
  field_name text,
  course_name text,
  capacity integer,
  tuition numeric,
  road_address text,
  latitude double precision,
  longitude double precision,
  geom geometry(Point,4326),
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index if not exists academies_admin_zone_idx on staging.academies(admin_zone_name);
create index if not exists academies_course_idx on staging.academies(course_name);
create index if not exists academies_geom_idx on staging.academies using gist(geom);

create table if not exists mart.education_market_monthly (
  admin_code text not null,
  admin_name text not null,
  base_month date not null,
  academy_count integer,
  math_academy_count integer,
  english_academy_count integer,
  academy_open_count integer,
  academy_close_count integer,
  school_count integer,
  school_age_population integer,
  household_count integer,
  apartment_trade_count integer,
  apartment_median_price numeric,
  transit_stop_count integer,
  competition_score numeric(6,2),
  demand_score numeric(6,2),
  accessibility_score numeric(6,2),
  opportunity_score numeric(6,2),
  model_version text not null default 'pilot-v0.1',
  source_lineage jsonb not null default '{}'::jsonb,
  generated_at timestamptz not null default now(),
  primary key(admin_code, base_month)
);

insert into registry.data_sources
(source_code,source_name,provider,source_url,api_base_url,collection_method,risk_level,license_name,commercial_use_allowed,redistribution_allowed,contains_personal_data,update_frequency,review_status,last_terms_checked_at)
values
('NEIS_ACADEMY','나이스 학원·교습소정보','교육부·시도교육청','https://open.neis.go.kr/','https://open.neis.go.kr/hub/acaInsTiInfo','OPEN_API','GREEN','공공 Open API',true,false,false,'WEEKLY','REVIEWED',now()),
('NEIS_SCHOOL','나이스 학교기본정보','교육부·시도교육청','https://open.neis.go.kr/','https://open.neis.go.kr/hub/schoolInfo','OPEN_API','GREEN','공공 Open API',true,false,false,'REALTIME','REVIEWED',now()),
('MOLIT_APT_TRADE','국토교통부 아파트 실거래가','국토교통부','https://www.data.go.kr/','https://apis.data.go.kr/','OPEN_API','GREEN','공공데이터 이용조건 확인',true,false,false,'REALTIME','REVIEWED',now()),
('KOSIS_POP_HH','KOSIS 인구·가구 통계','국가데이터처','https://kosis.kr/openapi/','https://kosis.kr/openapi/','OPEN_API','GREEN','KOSIS 공유서비스 이용정책',true,false,false,'MONTHLY','REVIEWED',now()),
('MOLIT_BUS_STOP','전국 버스정류장 데이터','국토교통부','https://www.data.go.kr/','https://apis.data.go.kr/','OPEN_API','GREEN','공공데이터 이용조건 확인',true,false,false,'ANNUAL','REVIEWED',now())
on conflict (source_code) do update set
  source_name=excluded.source_name, provider=excluded.provider, source_url=excluded.source_url,
  api_base_url=excluded.api_base_url, risk_level=excluded.risk_level,
  license_name=excluded.license_name, commercial_use_allowed=excluded.commercial_use_allowed,
  redistribution_allowed=excluded.redistribution_allowed, contains_personal_data=excluded.contains_personal_data,
  update_frequency=excluded.update_frequency, review_status=excluded.review_status,
  last_terms_checked_at=excluded.last_terms_checked_at, updated_at=now();

revoke all on schema registry, ingestion, raw_meta, staging, mart, compliance from anon, authenticated;
grant usage on schema registry, ingestion, raw_meta, staging, mart, compliance to service_role;
grant all privileges on all tables in schema registry, ingestion, raw_meta, staging, mart, compliance to service_role;
