# Firma Finans

Firmanın aylık gelir-gider dengesini, 15-20 kredi kartını, kredi taksitlerini ve POS tahsilatlarını tek yerden izleyen uygulama.
Android ve web (bilgisayarda tarayıcı) üzerinde çalışır. Veriler Supabase'de, yalnız sizin hesabınızla erişilir.

## Ne yapar?

| Ekran | İçerik |
|---|---|
| **Özet** | Bugünkü nakit, bu ay giren/çıkan, ay sonu beklenen bakiye, 90 günlük grafik, 7 günlük ödemeler, uyarılar |
| **Takvim** | Gün gün ödeme/tahsilat, gün sonu bakiyesi, gecikmişler |
| **Kartlar** | Tüm kartlar tek tabloda, toplu ekstre girişi, taksitler, ortak/kendi limit kullanımı |
| **Kredi** | Ödeme planı, kalan taksit, "ödendi" işaretleme |
| **POS** | Gün sonu brüt satış girişi; komisyon ve hesaba geçiş tarihleri otomatik |
| **Gelir-Gider** | Hareketler, düzenli kalemler (kira, maaş, SGK…), planlı tek seferlik kalemler |
| **Nakit tahmini** | 3/6/12 ay günlük bakiye, ilk eksi gün, "ekstreler tam" / "yalnız asgari" senaryoları |
| **Ödeme önerisi** | Nakit yetmezse hangi karta ne kadar ödeneceği (faizi yüksek olana öncelik, güvenlik nakdi korunur) |
| **Raporlar** | Aylık Excel (Özet, Hareketler, Kartlar, Kredi, POS) ve PDF yönetici özeti |

Android'de son ödeme gününden önce ve aynı gün bildirim gelir; kesim ertesi "ekstreyi girin" hatırlatılır.

## Temel kurallar

- **Nakit esası:** Kartla yapılan harcama ayrıca gider girilmez; kart ekstresi ödendiğinde bir kez çıkış olur.
  Kartla ödenen düzenli giderde (ör. elektrik) "Nasıl ödeniyor? → Kart" seçilir; kasadan değil o kartın ekstre tahmininden düşer.
- **Bugünkü nakit** = Ayarlar'da girdiğiniz son banka bakiyesi + ondan sonra kaydedilen hareketler + geçmesi beklenen POS tutarları.
  Bakiyeyi ara ara güncellemek tüm sapmaları sıfırlar.
- **Kesin / tahmini:** Girilmiş ekstre, kredi taksiti, yapılmış POS satışı kesindir. Gelecek POS satışı (son 90 gün ortalaması veya
  girdiğiniz aylık tahmin, eksi ihtiyat payı) ve girilmemiş ekstreler tahminidir; ekranlarda italik/gri görünür.
- **Faiz, asgari ve vergi oranları** koda gömülü değildir; kartlara ve Ayarlar'a siz girersiniz. Faiz tutarları tahmindir.
- **Tam kart numarası, son kullanma tarihi, CVV hiçbir yerde tutulmaz**; yalnızca son 4 hane.

## Kurulum (bir kez)

### 1. Supabase projesi

1. https://supabase.com adresinde **yeni bir proje** açın (bölge: Frankfurt/eu-central önerilir).
2. Sol menü **SQL Editor** → **New query**: `supabase/migrations/0001_init.sql` dosyasının tamamını yapıştırıp **Run**; ardından aynı şekilde `0002_card_snapshots.sql`.
3. **Authentication → Users → Add user → Create new user**: kendi e-posta ve güçlü bir şifre girin, "Auto confirm user" işaretli olsun.
4. **Authentication → Sign In / Providers → Email**: **"Allow new users to sign up" kapatın.** Böylece sizden başka kimse hesap açamaz.
5. **Project Settings → API Keys**: Project URL ve **publishable** anahtarı kopyalayın.
   `service_role` / `secret` anahtarını **asla** uygulamaya koymayın.

### 2. Uygulama ayarı

`env/dev.example.json` dosyasını `env/dev.json` olarak kopyalayıp iki değeri yazın. `env/dev.json` git'e girmez.

### 3. Çalıştırma

```
# Bilgisayarda (Chrome)
flutter run -d chrome --dart-define-from-file=env/dev.json

# Telefona kurulacak APK
flutter build apk --release --dart-define-from-file=env/dev.json
# -> build/app/outputs/flutter-apk/app-release.apk

# Web sürümü (bir sunucuya koymak için)
flutter build web --release --dart-define-from-file=env/dev.json
```

Supabase ayarı yoksa uygulama **demo modunda** örnek verilerle açılır (18 kart, 1 kredi, 2 POS, 90 günlük satış).
Demo'yu açıkça açmak için: `flutter run -d chrome --dart-define=DEMO=true`. Demo'da değişiklikler kaydedilmez.

## İlk kullanım sırası

Özet ekranı boşken bir kontrol listesi gösterir:

1. Ayarlar → **Hesap** ekleyin, bugünkü bakiyeyi girin. Güvenlik nakdi ve kart faizi vergi oranını ayarlayın.
2. Ayarlar → **Bankalar**: kartların bankaları; kartlar ortak firma limitini paylaşıyorsa limiti bankaya girin.
3. Kartlar → **Kart ekle**: kesim günü, son ödeme günü, asgari oranı, aylık akdi faiz, beklenen aylık diğer harcama.
   Kayıttan sonra **kart durumu** formu açılır: toplam/kullanılabilir limit, hesap kesim ve son ödeme tarihi, ekstre borcu,
   asgari ödeme, toplam kalan borç, dönem içi işlemler, onayda bekleyen ve tüm bekleyen taksitler (banka uygulamasındaki
   değerler; boş bırakılan alan kaydedilmez). Kalan ekstre borcu ve sonraki hesap kesim tarihi kendiliğinden hesaplanır.
   Sonra kart detayındaki **Durum gir** ile güncellenir. Kullanılabilir limit girilmişse limit kullanımı bankanın değeriyle,
   dönem içi işlemler + onayda bekleyen girilmişse sıradaki ekstre tahmini en az bu tutarla hesaplanır (taksit payları bu tutarın içinde sayılır).
4. Kartlar → **Toplu ekstre girişi**: son kesilen ekstrelerin tutarları (her ay tekrar edilecek tek iş).
5. Kart detayı → **Taksit ekle**: devam eden taksitli harcamalar.
6. Kredi → **Kredi ekle**: aylık taksit, taksit sayısı, 1. vade, daha önce ödenmiş taksit sayısı.
7. POS → cihaz ve satış türleri (komisyon %, bloke gün); her akşam **Gün sonu gir**.
8. Gelir-Gider → **Düzenli kalemler**: kira, maaş, SGK, muhasebe vb.

Ödeme yaptıkça ilgili satırdaki ✓ / **Öde** ile işaretleyin.

## Geliştirme

```
flutter test        # hesap motoru, biçimlendirme, demo verisi, rapor üretimi
flutter analyze
```

Mimari ve dikkat edilecekler için `CLAUDE.md`.

Fontlar: `assets/fonts/` altındaki Roboto (Apache 2.0, lisans dosyası yanında) PDF'te Türkçe karakterler için gömülür.
