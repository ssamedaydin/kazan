# Kazan

Yemek üretim (catering) şirketleri için ERP demosu ve WhatsApp'tan sipariş alma altyapısı.

| Görünüm | Adres |
|---|---|
| Profesyonel | https://ssamedaydin.github.io/kazan/ |
| Sade | https://ssamedaydin.github.io/kazan/sade.html |
| Gizlilik politikası | https://ssamedaydin.github.io/kazan-gizlilik/ |

## Depoda neler var

```
index.html                                   Profesyonel görünüm (tek dosya; WhatsApp Siparişleri ekranı dahil)
sade.html                                    Sade görünüm (rol seçimi + yol haritası)
supabase/kurulum.sql                         Veritabanı tabloları, yetkiler, RLS kuralları, örnek veriler
supabase/functions/whatsapp-webhook/index.ts WhatsApp mesajlarını alan, yapay zekâyla çözen ve cevaplayan fonksiyon
```

İki HTML dosyası da kendi başına çalışır; derleme adımı yoktur. Demo verileri tarayıcıda (localStorage) tutulur.

## Mimari

```
Müşteri WhatsApp'tan yazar
        │
        ▼
Meta WhatsApp Cloud API ──webhook──▶ Supabase Edge Function (whatsapp-webhook)
                                          │  1. imzayı doğrular (WA_APP_SECRET)
                                          │  2. mesajı wa_mesajlar'a yazar (aynı mesaj iki kez işlenmez)
                                          │  3. numara firma_telefonlar'da kayıtlı mı bakar
                                          │  4. Claude API ile mesajı siparişe çevirir (tarih, öğün, kalemler)
                                          │  5. siparisler'e yazar, müşteriye Onayla / Düzelt düğmeleri gönderir
                                          ▼
                                     Supabase veritabanı ◀── index.html → WhatsApp Siparişleri (operatör girişiyle, canlı)
```

## Gizli bilgiler — depoya ASLA konmaz

Depo herkese açıktır. Aşağıdakiler yalnızca **Supabase → Edge Functions → Secrets** bölümünde durur:

| Ad | Ne | Nereden alınır |
|---|---|---|
| `WA_TOKEN` | Kalıcı WhatsApp erişim anahtarı | Meta İşletme Ayarları → Sistem kullanıcıları → `kazan-sunucu` → Jeton oluştur |
| `WA_APP_SECRET` | Uygulama gizli anahtarı (imza kontrolü) | developers.facebook.com → Uygulama → Ayarlar → Temel |
| `WA_VERIFY_TOKEN` | Webhook doğrulama kelimesi (kendimiz belirledik) | Meta'daki webhook ayarına yazılanla aynı olmalı |
| `WA_PHONE_ID` | Gönderen numaranın kimliği | WhatsApp → API Kurulumu (gizli değil, test numarası: `1414880731717748`) |
| `ANTHROPIC_API_KEY` | Claude API anahtarı | console.anthropic.com → API Keys |

`SUPABASE_URL` ve `SUPABASE_SERVICE_ROLE_KEY` Supabase tarafından fonksiyona otomatik verilir.

`index.html` içinde yalnızca Supabase'in **publishable** (herkese açık olacak şekilde tasarlanmış) anahtarı bulunur. Tablolar RLS ile korunduğundan bu anahtarla giriş yapmadan hiçbir veri okunamaz.

Supabase gizli değerleri kaydedildikten sonra tekrar göstermez. Kalıcı WhatsApp anahtarını bir şifre yöneticisinde saklayın; kaybolursa yenisini üretip Secrets'ta güncellemek yeterlidir.

## Sıfırdan kurulum

### 1. Supabase

1. **SQL Editor** → `supabase/kurulum.sql` içeriğini yapıştır → Run. En alttaki örnek telefonu (`905XXXXXXXXX`) ve ürünleri kendinize göre değiştirin.
2. **Edge Functions** → Deploy a new function → adı `whatsapp-webhook` → `supabase/functions/whatsapp-webhook/index.ts` içeriğini yapıştır → Deploy.
3. Fonksiyonun ayarlarında **Verify JWT** kapalı olmalı (Meta kendi imzasıyla gelir, Supabase oturumuyla değil).
4. **Edge Functions → Secrets**: yukarıdaki beş değeri ekleyin.
5. Operatör: **Authentication → Users → Add user** ile kullanıcı oluşturun, sonra `kurulum.sql` sonundaki operatör ekleme satırını e-postasıyla çalıştırın.

Fonksiyon adresi: `https://<proje-ref>.supabase.co/functions/v1/whatsapp-webhook`

### 2. Meta (WhatsApp Cloud API)

Mevcut kayıtlar: uygulama **Uygulama Bağlantı** (App ID `2333461577510567`), işletme portföyü **Samed Media**, WABA ID `1152884300439624`, test numarası **+1 555 144 4843**.

1. Uygulama → WhatsApp → **Yapılandırma** → Webhook:
   - Geri arama URL'si: fonksiyon adresi
   - Doğrulama jetonu: `WA_VERIFY_TOKEN` ile aynı kelime
   - Webhook alanları: **messages** → Abone ol
2. Uygulama **Yayında (Live)** olmalı; bunun için gizlilik politikası adresi ve veri silme adresi (`…/kazan-gizlilik/#veri-silme`) gerekli.
3. WABA'yı uygulamaya abone edin (webhook gelmiyorsa ilk yapılacak şey de budur):

   ```powershell
   $t = "KALICI_ANAHTAR_BURAYA"   # yalnızca kendi bilgisayarınızda, kimseyle paylaşmadan
   curl.exe -X POST "https://graph.facebook.com/v25.0/1152884300439624/subscribed_apps" -H "Authorization: Bearer $t"
   ```

   Kontrol: aynı adrese `-X GET` ile istek atın; uygulama listede görünmeli.
4. Test numarası yalnızca **API Kurulumu → Alıcı numaraları** listesine eklenmiş numaralara yazabilir.

### 3. Yayın (GitHub Pages)

Depo → Settings → Pages → Branch: `main`, klasör `/ (root)`. Başka bir Supabase projesine geçilirse `index.html` içindeki `SB_URL` ve `SB_KEY` değerleri o projenin adresi ve Publishable key'i (Project Settings → API Keys) ile değiştirilir.

## Sorun giderme

| Belirti | Olası neden | Çözüm |
|---|---|---|
| Mesajlar `wa_mesajlar`'a hiç düşmüyor | WABA'nın uygulama aboneliği düşmüş | Yukarıdaki `subscribed_apps` POST komutunu tekrar çalıştırın |
| Hiçbir mesaj gelmiyor, Meta panelindeki Test düğmesi de düşmüyor | Webhook adresi/doğrulama hatalı veya **messages** alanına abone değil | Yapılandırma → Webhook'u kontrol edin; Test örneği her seferinde aynı kimlikle geldiği için yalnızca ilk sefer kaydolur |
| Fonksiyon loglarında `401 Bad signature` | `WA_APP_SECRET` yanlış | Uygulama → Ayarlar → Temel'den tekrar kopyalayın |
| Loglarda `Gönderim hatası 401` | `WA_TOKEN` süresi dolmuş (geçici anahtar) | Sistem kullanıcısından kalıcı anahtar üretip Secrets'ta güncelleyin |
| Loglarda `permission denied for table …` (42501) | service_role tablo yetkisi eksik | `kurulum.sql`'i tekrar çalıştırın (yetkileri yeniden verir) |
| Müşteriye "Bu numara sistemimizde kayıtlı değil" gidiyor | Numara `firma_telefonlar`'da yok ya da farklı yazılmış | Numarayı `90…` biçiminde, + ve boşluk olmadan ekleyin |
| Müşteriye "Mesajınızı şu an işleyemedik" gidiyor | Claude API anahtarı geçersiz veya bakiye bitti | `ANTHROPIC_API_KEY` ve Console'daki bakiyeyi kontrol edin |
| Operatör ekranı boş / "yetkiniz yok" | Kullanıcı `operatorler` tablosunda değil | Operatör ekleme satırını çalıştırın |
| Supabase Logs'ta yeni kayıt görünmüyor | Log ekranı eski kalmış | Sayfayı yenileyin veya Live görünümüne geçin |

## Notlar

- Model: `claude-haiku-5-5`, zorunlu araç çağrısıyla (`siparis_kaydet`) yapılandırılmış çıktı; sonuç kodda ayrıca doğrulanır.
- Graph API sürümü: `v25.0`.
- 1 Ekim 2026'dan itibaren WhatsApp servis mesajları da ücretlendirilmektedir; numara başına aylık ücretsiz kota için Meta'nın güncel fiyatlandırma sayfasına bakın.
