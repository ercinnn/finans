# finans (Firma Finans)

Tek kullanıcılı firma nakit akışı uygulaması: 15-20 kredi kartı (ekstre + taksit, ortak/kendi limit), sabit taksitli kredi,
POS tahsilatı, düzenli/planlı gelir-gider, 3-12 ay nakit tahmini, kart ödeme önerisi, Excel/PDF rapor, Android yerel hatırlatma.
Flutter (Android + web) + Supabase (Auth + Postgres + RLS). Arayüz ve kullanıcıyla iletişim Türkçe.
Kullanıcı dokümantasyonu: README.md. Git: github.com/ercinnn/finans (herkese açık), dal `main`.
Web yayını: https://ercinnn.github.io/finans/ — `main`'e push'ta `.github/workflows/pages.yml` test + derleme + Pages
(değişken `SUPABASE_URL`, secret `SUPABASE_PUBLISHABLE_KEY`; base-href `/finans/`, rotalar hash olduğu için 404 sorunu yok).

## Mimari

```
lib/
  engine/     SAF DART hesap motoru — package:flutter İMPORT EDİLMEZ
              dates (YearMonth, ay sonu kırpma), card_engine (dönem/son ödeme, taksit payı, gelecek ekstre tahmini, limit),
              pos_engine (net, geçiş tarihleri, satış tahmini), obligations (tüm kaynaklar -> CashEvent + açılış nakdi),
              forecast (günlük bakiye, aylık özet), payment_planner (öneri), month_report (gerçekleşen ay özeti)
  data/       models.dart (saf dart, toJson/fromJson snake_case), repository (Tables + arayüz),
              supabase_repository (1000'lik sayfalama), demo_repository (bellekte, Random(42) ile 18 kart/1 kredi/2 POS/90 gün satış)
  app/        state.dart (Riverpod 3, kod üretimsiz), router (go_router ShellRoute), shell (rail / alt çubuk + Menü), app
  core/       utils/format.dart (kuruş <-> metin), theme (FinanceColors extension), widgets (common, forms, data_view)
  features/   her ekran tek klasör; shared/ (pay_dialog, event_tile, balance_chart)
  services/   notifications (kIsWeb'de no-op; gün başına tek bildirim), export (excel+pdf, file_saver koşullu import)
supabase/migrations/0001_init.sql   şema + RLS; 0002_card_snapshots.sql kart durumu. CLI/node yok: SQL Editor'de çalıştırılır
                                    (ikisi de canlı projede çalıştırıldı; yeni migration da elle/tarayıcıyla uygulanmalı)
assets/fonts/   Roboto regular/bold (Flutter SDK material_fonts'tan, Apache 2.0) — PDF'te Türkçe karakter için
test/           engine/engine_test (26), format_test, demo_and_reminders_test, export_test — toplam 33
```

Tüm veri tek seferde yüklenir (`FinanceData`), her yazmadan sonra `FinanceNotifier.reload()` baştan yükler ve
hatırlatmaları yeniden kurar. Hesaplar her build'de baştan yapılır; veri küçük.
İlk yüklemede hesap/kart/kategori yoksa varsayılan kategoriler otomatik eklenir (`defaultCategories()`, state.dart).

## Değişmez kurallar

- **Para = kuruş `int`/`bigint`.** `double` yalnız oranlarda. Bölmede artık kuruş son taksite.
- **Tarih = UTC gece yarısı `DateTime`** (`ymd`, `dateOnly`). Dönemler `YearMonth`, DB'de ayın 1'i `date`.
- **Nakit esası, çift sayım yok:** kart harcaması gider değildir; ekstre ödemesi (`transactions.statement_id`) çıkıştır.
  `recurring_items.card_id` doluysa kalem kasadan değil kartın ekstre tahmininden geçer (obligations bunu atlar).
- **Açılış nakdi:** hesap başına son `balance_snapshots` (gün sonu kabul) + sonrası hareketler
  (`txnAfterSnapshot`: aynı gün ise `created_at > taken_at`) + görüntü tarihinden sonra, bugünden önce düşen POS geçişleri.
  Bugün ve sonrası geçişler olaydır. `month_report` POS'u `date < today` ile sayar (özette çift sayım olmasın).
- **Gecikmiş** (vadesi geçmiş, işaretlenmemiş) kalemler bugüne yazılır. Ekstrede yalnız ödenmemiş **asgari** gecikmiş sayılır;
  kalan, bir sonraki dönemin tahminine `total - max(paid, min)` olarak devreder.
- POS olayları (gerçek ve tahmini) **gün + cihaz başına tek kalemde** birleştirilir; parça/satış türü başına satır üretme.
- **Kart durumu** (`card_snapshots`, kart+gün tekil): bankanın gösterdiği kullanılabilir limit, toplam borç, dönem içi,
  onayda bekleyen, bekleyen taksitler; alanlar nullable. Kullanılabilir limit varsa limit havuzu `limit - available` (asOf dolu),
  yoksa yaklaşık. Durum tarihi bir tahmini dönemin (önceki kesim, kesim] aralığındaysa o dönemin `otherPart`'ı
  `max(beklenen, dönem içi + onayda - taksit payı - düzenli kart gideri)` olur (kullanıcı: bankalar taksit payını dönem borcuna katıyor).
  Kalan ekstre borcu ve sonraki kesim tarihi saklanmaz, hesaplanır. Formu: `CardStatusForm`; yeni kartta kayıttan sonra açılır.
- Ödeme önerisi listesi `buildEvents`'ten değil doğrudan `projectCard`'dan kurulur: asgarisi ödenmiş ama bakiyesi kalan
  ekstre olay listesinde 0 tutarlı olduğu için düşer, yine de öneriye girmeli. Tahmini ekstreler faiz toplamına girmez.
- **Oranlar/mevzuat koda gömülmez** (asgari %, akdi faiz, BSMV/KKDF): kullanıcı girer.
- **Tam kart no/SKT/CVV tutulmaz**; `last4` CHECK ile 4 rakam.
- Silme: DB'de FK'lar çoğunlukla `restrict`; formlar silmeden önce bağlı kayıt kontrolü yapıp anlaşılır hata verir
  (bağlı kayıt varsa "pasif yap" önerilir). Yeni tablo/ilişki eklerken bu kontrolü de ekle.

## Komutlar

```
flutter test
flutter analyze
dart format -l 140 lib test
flutter run -d chrome --dart-define=DEMO=true
flutter run -d chrome --dart-define-from-file=env/dev.json
flutter build apk --release --dart-define-from-file=env/dev.json
MSYS_NO_PATHCONV=1 flutter build web --release --dart-define-from-file=env/dev.json
EXPORT_DIR=<klasör> flutter test test/export_test.dart   # Excel/PDF'i gözle kontrol için dosyaya yazar
MSYS_NO_PATHCONV=1 flutter build web --release --dart-define=DEMO=true -o build/web_demo   # gerçek veriye dokunmadan UI denemek için
gh run list --repo ercinnn/finans --limit 3 ; gh run watch <id> --repo ercinnn/finans --exit-status   # yayın takibi
```

`env/dev.json` gitignore'da (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`). Ayar yoksa `Env.demo` true olur.
Commit/push yalnız kullanıcı isteyince; push = canlı site güncellenir (CI testleri geçerse). Yeni migration varsa push'tan
önce canlı Supabase'e uygulanmalı, yoksa yayındaki uygulama olmayan tabloyu sorgular.
Şifre, API anahtarı, GitHub secret gibi değerleri kullanıcı kendisi girer (`! gh secret set ...` şeklinde komut önerilir).

## Gotcha'lar

- **flutter_local_notifications 22.x'te sabit** — 23.x Android compileSdk 37 istiyor; bu makinede SDK
  `platforms/android-37.0` adıyla kuruluyor ve AGP `android-37` bulamıyor. Yükseltmeden önce AGP/SDK uyumunu kontrol et.
- Bildirimler `inexactAllowWhileIdle` (tam alarm izni yok, birkaç dakika sapabilir). Desugaring + boot receiver manifestte.
  Webden girilen kayıt telefona, uygulama orada bir kez açılınca yansır. Saat geçtiyse bugünün bildirimi kurulmaz.
- Release APK için `INTERNET` izni ana manifestte (Flutter şablonu yalnız debug/profile'a koyar).
- Supabase 2.18: `Supabase.initialize(publishableKey: ...)` (`anonKey` deprecated). Settings tek satır, `upsert(onConflict: 'user_id')`.
- RLS açık ama **`force` değil** — SQL Editor (postgres rolü) tablolara bakabilsin diye bilerek.
- Postgrest builder'ları lazy: her zaman `await`.
- Paket sürümleri eğitim verisinden yeni (go_router 18, riverpod 3.5, fl_chart 1.3, excel 4): API'yi tahmin etme,
  `$LOCALAPPDATA/Pub/Cache/hosted/pub.dev/<paket>/lib` altından kontrol et.
- Riverpod 3: `AsyncValue.value` nullable (valueOrNull yok); StateProvider legacy, Notifier kullanılıyor.
- `dart format` satır uzunluğu 140. Orphan Gradle daemon'ları: `cd android && ./gradlew --stop`.
- `CardForm`'da "Aylık gecikme faizi" `RateField` olduğu için zorunlu; kayıt kodu ise boşsa 0 kabul ediyor (tutarsız, dokunulmadı).
- GitHub Actions: checkout@v4, configure-pages@v5, upload-pages-artifact@v3, deploy-pages@v4 "Node.js 20 deprecated" uyarısı
  veriyor (şimdilik Node 24'te çalışıyor). Yükseltirken sürümlerin varlığını kontrol et.

## Tarayıcıda doğrulama (claude-in-chrome)

- Web release build'i `build/web` içinde `python -m http.server 8765 --bind 127.0.0.1` ile servis et (DWDS gerekmez).
- `flutter_service_worker` eski sürümü önbellekler: JS ile service worker kayıtlarını ve `caches`'i temizleyip `?v=N` ile aç.
- `resize_window` bu makinede pencereyi küçültmüyor. Dar ekranı görmek için `build/web/_frame.html` gibi geçici bir sayfada
  390px'lik `<iframe src="/index.html#/rota">`'lar aç (data: URL'lere gidilemiyor). İşin sonunda dosyayı sil.
- İndirmeleri doğrulamak için `HTMLAnchorElement.prototype.click`'i kancala: `download` adını ve blob boyutunu kaydet.
- Yeni UI'ı gerçek hesapta değil demo build'de (`build/web_demo`, port 8766) dene; gerçek veriye test kaydı girme.
- Supabase SQL Editor: `monaco.editor.getEditors()[0].setValue(sql)` + "Run" butonu. RLS'yi `do $$` döngüsünde açan SQL'de
  "Potential issue detected" çıkar → "Run and enable RLS" zararsız. Kaydedilmemiş sorgu sekme kapatmayı/gezinmeyi engeller
  (önce "Save"). Tarayıcı aracı sayfadan API anahtarı okumayı engeller → kullanıcıdan iste, aşmaya çalışma.
- Ekran görüntüsü bazen 30 sn zaman aşımına uğruyor; `find`/`read_page`/JS ile devam et.

## Durum (2026-11-30)

- 33 test yeşil, analyze temiz. Web canlıda (GitHub Pages, ilk CI yayını başarılı, giriş ekranı Supabase modunda açılıyor).
  APK (demo, 64,8 MB, debug imzalı) kart durumu özelliğinden önce derlenmişti; kullanıcı APK'yı en sona bıraktı.
- Demo modunda Chrome'da uçtan uca denendi: kısmi kart ödemesi → kalan/asgari/bugünkü nakit doğru güncellendi; dar ekran düzeni;
  Excel (5 sayfa) ve PDF üretimi; PDF açılıp Türkçe karakter ve ₺ kontrol edildi.
- **Supabase projesi kuruldu (2026-11-29):** `finans`, ref `eyymfumfcmsvutjiexvj`, Avrupa bölgesi, Free plan.
  `0001_init.sql` + `0002_card_snapshots.sql` çalıştırıldı (17 tablo, hepsinde RLS + `owner_all`, anon yetkisi 0).
  Yeni kayıtlar kapalı.
  Proje "yeni tablolara otomatik API erişimi" KAPALI açıldı: yeni tablolarda `grant ... to authenticated` elle yazılmalı.
  `env/dev.json` dolu; kullanıcı Auth'a eklendi. Web'de doğrulandı: giriş, yenilemede oturum ve kayıt kalıcılığı,
  11 varsayılan kategori + settings satırı otomatik eklendi, hesap silmede snapshot cascade; anon REST isteği 401
  (permission denied). Kullanıcının gerçek verisi var: test kaydı eklenirse sonra silinmeli.
- **Bildirimler gerçek Android cihazda doğrulanmadı** (cihaz bağlı değildi).
- Android `applicationId`: `com.firmafinans.finans` (yayından sonra değiştirilemez). Play Store kapsam dışı; kullanıcı onayı
  olmadan yapılmaz. Öncelik web; APK en sonda derlenecek.
- Kullanıcı form alanlarını sordu (kesim/son ödeme günü = yalnız gün sayısı; aylık akdi faiz = yüzde, ör. 4,25). Hanelerin
  altına bu ipuçlarını eklemek önerildi, karar bekliyor.
