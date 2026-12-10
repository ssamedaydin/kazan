-- =====================================================================
-- Kazan · WhatsApp sipariş altyapısı — veritabanı kurulumu
-- Supabase panelinde: SQL Editor → New query → yapıştır → Run
--
-- Bu dosya sıfırdan kurulum içindir ve birden fazla kez çalıştırılabilir
-- (var olan tabloları silmez, eksik olanları ekler).
-- Fonksiyonun (supabase/functions/whatsapp-webhook) ve operatör ekranının
-- (index.html → WhatsApp Siparişleri) kullandığı alanlara göre yazıldı;
-- canlı projedeki tablolarla küçük farklar (sütun sırası, ek alanlar) olabilir.
--
-- İçinde hiçbir gizli anahtar yoktur. Anahtarlar Supabase → Edge Functions
-- → Secrets bölümüne girilir (README'ye bakın).
-- =====================================================================

-- ---------- 1. Gelen WhatsApp mesajlarının ham kaydı ----------
create table if not exists public.wa_mesajlar (
  id          bigint generated always as identity primary key,
  wa_id       text not null unique,          -- Meta'nın mesaj kimliği; aynı mesaj iki kez işlenmez
  telefon     text not null,                 -- gönderen, ülke koduyla, + işareti olmadan (905xx…)
  ad          text,                          -- WhatsApp profil adı
  tur         text not null,                 -- text, interactive, image …
  metin       text,
  ham         jsonb not null,                -- Meta'dan gelen mesajın tamamı
  created_at  timestamptz not null default now()
);

-- ---------- 2. Müşteri firmalar ve sipariş verebilen telefonlar ----------
create table if not exists public.firmalar (
  id          bigint generated always as identity primary key,
  ad          text not null unique,
  created_at  timestamptz not null default now()
);

create table if not exists public.firma_telefonlar (
  telefon     text primary key,              -- bir numara tek firmaya bağlıdır
  firma_id    bigint not null references public.firmalar(id) on delete cascade,
  kisi        text,                          -- isteğe bağlı: numaranın sahibi
  created_at  timestamptz not null default now()
);

-- ---------- 3. Sipariş verilebilecek ürünler (yapay zekânın kataloğu) ----------
create table if not exists public.urunler (
  id          bigint generated always as identity primary key,
  ad          text not null unique,          -- siparişe bu adla yazılır
  es_anlamlar text[] not null default '{}'   -- müşterinin yazabileceği diğer adlar
);

-- ---------- 4. Siparişler ----------
create table if not exists public.siparisler (
  id          bigint generated always as identity primary key,
  firma_id    bigint not null references public.firmalar(id),
  telefon     text not null,
  ham_metin   text not null,                 -- müşterinin yazdığı mesaj
  tarih       date,                          -- teslim günü
  ogun        text check (ogun in ('OGLE', 'AKSAM', 'GECE')),
  kalemler    jsonb,                         -- [{"urun": "...", "adet": 40}, …]
  durum       text not null default 'onay_bekliyor',
  created_at  timestamptz not null default now()
);

-- Durumlar:
--   onay_bekliyor  → müşteriye Onayla/Düzelt düğmeleri gitti
--   onaylandi      → müşteri onayladı, operatör işleyecek
--   duzeltilecek   → müşteri Düzelt'e bastı
--   anlasilamadi   → eksik/bilinmeyen bilgi, müşteriden yeniden istendi
--   elle_bakilacak → yapay zekâ çalışmadı, operatör bakmalı
--   islendi / reddedildi / kapatildi → operatörün son kararı
alter table public.siparisler drop constraint if exists siparis_durum_gecerli;
alter table public.siparisler add constraint siparis_durum_gecerli check (durum in (
  'onay_bekliyor', 'onaylandi', 'duzeltilecek', 'anlasilamadi', 'elle_bakilacak',
  'islendi', 'reddedildi', 'kapatildi'
));

create index if not exists siparisler_durum_idx on public.siparisler (durum);
create index if not exists siparisler_telefon_idx on public.siparisler (telefon);

-- ---------- 5. Operatörler (operatör ekranına girebilecek kullanıcılar) ----------
create table if not exists public.operatorler (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  created_at  timestamptz not null default now()
);

-- Giriş yapan kullanıcı operatör mü? (RLS kurallarında kullanılır)
create or replace function public.operator_mu()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.operatorler where user_id = auth.uid());
$$;

revoke all on function public.operator_mu() from public;
grant execute on function public.operator_mu() to authenticated;

-- ---------- 6. Satır düzeyi güvenlik (RLS) ----------
alter table public.wa_mesajlar      enable row level security;
alter table public.firmalar         enable row level security;
alter table public.firma_telefonlar enable row level security;
alter table public.urunler          enable row level security;
alter table public.siparisler       enable row level security;
alter table public.operatorler      enable row level security;

-- Fonksiyon service_role ile çalışır (RLS'i atlar) ama tablo yetkisi yine gerekir.
grant select, insert, update on public.wa_mesajlar, public.siparisler to service_role;
grant select on public.firmalar, public.firma_telefonlar, public.urunler to service_role;

-- Operatör ekranı (giriş yapmış kullanıcı): okur, yalnızca sipariş durumunu değiştirir.
grant select on public.wa_mesajlar, public.firmalar, public.siparisler, public.operatorler to authenticated;
grant update (durum) on public.siparisler to authenticated;

-- Herkese açık (anon) anahtarla hiçbir tablo okunamaz.
revoke all on public.wa_mesajlar, public.firmalar, public.firma_telefonlar,
              public.urunler, public.siparisler, public.operatorler from anon;

drop policy if exists "operator okur" on public.wa_mesajlar;
create policy "operator okur" on public.wa_mesajlar
  for select to authenticated using (public.operator_mu());

drop policy if exists "operator okur" on public.firmalar;
create policy "operator okur" on public.firmalar
  for select to authenticated using (public.operator_mu());

drop policy if exists "operator okur" on public.siparisler;
create policy "operator okur" on public.siparisler
  for select to authenticated using (public.operator_mu());

drop policy if exists "operator durum gunceller" on public.siparisler;
create policy "operator durum gunceller" on public.siparisler
  for update to authenticated using (public.operator_mu()) with check (public.operator_mu());

drop policy if exists "kendi kaydini okur" on public.operatorler;
create policy "kendi kaydini okur" on public.operatorler
  for select to authenticated using (user_id = auth.uid());

-- =====================================================================
-- 7. Örnek veriler — kendi bilgilerinizle değiştirip çalıştırın
-- =====================================================================

-- Firma ve sipariş verebilecek numara (ülke koduyla, + ve boşluk olmadan)
insert into public.firmalar (ad) values ('Test Firması A.Ş.')
on conflict (ad) do nothing;

insert into public.firma_telefonlar (telefon, firma_id)
select '905XXXXXXXXX', id from public.firmalar where ad = 'Test Firması A.Ş.'
on conflict (telefon) do update set firma_id = excluded.firma_id;

-- Ürün kataloğu (örnek)
insert into public.urunler (ad, es_anlamlar) values
  ('4 Kap Tabldot',  '{"4 kap","tabldot","4lü","dörtlü menü"}'),
  ('Rol Menü',       '{"rol","rollü"}'),
  ('Kumanya',        '{"kumanya","paket yemek"}'),
  ('Kahvaltı',       '{"kahvaltı","kahvaltılık"}'),
  ('Diyet Menü',     '{"diyet","diyet yemek"}'),
  ('Vejetaryen Menü','{"vejetaryen","etsiz"}'),
  ('Ayran',          '{"ayran"}')
on conflict (ad) do nothing;

-- Operatör ekleme: önce Supabase → Authentication → Users → Add user ile
-- kullanıcıyı oluşturun, sonra e-postasını yazıp çalıştırın.
-- insert into public.operatorler (user_id)
-- select id from auth.users where email = 'operator@ornek.com'
-- on conflict do nothing;
