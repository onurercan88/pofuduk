# Uzun vadeli analiz — "Önümüzdeki Günlerde Hava Nasıl?"

Mevcut uygulamaya eklenen modül. Mevcut `WeatherRepository` akışına (WeatherKit → Open-Meteo) dokunmaz.
Kaynak koşulları **2026-11-30** tarihinde kontrol edildi; yayından önce yeniden kontrol edilmeli.

## 1. Kaynak doğrulaması

| Kaynak | Rol | Erişim (gözlenen) | Lisans / ticari kullanım | Durum |
|---|---|---|---|---|
| NOAA/NCEP **GEFS** (GFS Ensemble) | Ana uzun vade | NOMADS GRIB filtre + HTTPS dizin; AWS `noaa-gefs-pds` aynası | NWS içeriği kamu malı; onay/ortaklık ima edilemez, değiştirilen veri "resmî NOAA verisi" gibi sunulamaz | ✅ uygulandı |
| ECMWF Open Data (IFS ENS, AIFS ENS) | Karşılaştırma | `data.ecmwf.int/forecasts`, bulut aynaları | CC BY 4.0 + ECMWF kullanım şartları; ticari kullanım ve yeniden dağıtım atıfla serbest | ⛔ sunucu gerekir |
| DWD ICON / ICON-EU / EPS | Ek karşılaştırma | `opendata.dwd.de/weather/nwp/` | CC BY 4.0, "Source: Deutscher Wetterdienst" (işlenmişse "Based on data from …") | ⛔ sunucu gerekir |
| ECCC GEM / GEPS | Ek model | `dd.weather.gc.ca/today/ensemble/geps/` | ECCC Data Services End-use Licence; ticari kullanım serbest, atıf zorunlu | ⛔ sunucu gerekir |
| Wetterzentrale | Yalnızca yöntem referansı | Web sayfaları | CC BY-NC 4.0; ticari kullanım için başvuru gerekli | 🔒 veri/görsel alınmaz |

### GEFS (NOAA)
- 31 üye: `gec00` (kontrol) + `gep01…gep30`. Çalıştırmalar 00/06/12/18 UTC.
- `pgrb2a` 0.5°: 3 saatlik adımlar f000–f240, sonra 6 saatlik f246–f384 (16 gün). 00Z'de f840'a kadar uzantı var; **kullanılmıyor**.
- `pgrb2s` 0.25° yalnızca f240'a kadar (hamle, çiy noktası vb. için ileride).
- Alınan değişkenler: `TMP` 2 m, `TMP` 850 hPa, `TMAX`/`TMIN` 2 m, `APCP`. Aynı dosyalarda ayrıca var (henüz alınmıyor): `RH` 2 m, `UGRD`/`VGRD` 10 m, `PRMSL`, `HGT` 500 mb, `CAPE`, `CSNOW`/`CRAIN`.
- `APCP`, `TMAX`, `TMIN` pencerelidir; pencere 6 saatte bir sıfırlanır. 6'nın katı olan adımlar tam 6 saatlik, birbiriyle çakışmayan pencere verir.
- Filtre yanıtı GRIB2 **basit paketleme (5.0)**; nokta çevresi için dosya başına ~1 kB.
- NOMADS OpenDAP kaldırıldı (NOMADS "What's new" sayfası; NWS SCN25-81 özetine göre son tarih 2026-01-20'den 2026-02-23'e ertelenmiş — bildirim metni okunmadı). Kullanılmıyor.
- İstek sınırı: resmî sayfada sayı bulunamadı. NWS "scn21-32" IP başına sınır uyguladığını söylüyor; üçüncü taraf kaynaklar 120/dk diyor, 60/dk önerisi de gündeme gelmiş. Varsayılan **60/dk**, sınır yanıtında hemen durulur.
- Atıf metni: "Veri: NOAA/NCEP GEFS. NOAA bu uygulamayı onaylamaz; değerler Pofuduk tarafından işlenmiştir."

### ECMWF
- IFS ENS `enfo`: 50 pertürbe üye, 0.25° (2026-10-20'den beri ayrıca 0.1°). 00/12Z: 0–144 h 3 saatlik, 150–360 h 6 saatlik (00Z f360 mevcut). 06/18Z yalnız 144 h. AIFS ENS: 360 h, 6 saatlik.
- `2t`, `t` 850 hPa, `tp` açık veride var (indeks dosyasında doğrulandı).
- GRIB2 **CCSDS** sıkıştırma; nokta/alan kesme servisi yok: yalnız HTTP Range ile **küresel** alan (~320–390 kB / alan / üye). 50 üye × 3 değişken × 61 adım ≈ 3 GB → telefonda imkânsız.
- Saklama süresi kısa (resmî sayfalar çelişkili: ~2–3 gün / ~4 gün). Eşzamanlı bağlantı sınırı 500–2000 (tüm kullanıcılar).
- Atıf: "© [yıl] European Centre for Medium-Range Weather Forecasts (ECMWF)", www.ecmwf.int, CC BY 4.0 bağlantısı, sorumluluk reddi, değişiklik belirtimi.

### DWD ICON
- ICON-EU: 25.45°W–63.98°E, 24.86°N–71.64°N → **Türkiye kapsam içinde** (sınırlardan çıkarım). Düzenli ızgara 0.0625°, 00/06/12/18Z +120 h. Deterministik.
- ICON global: ikosahedral ızgara, 13 km, 00/12Z +180 h.
- ICON-EPS (sunucuda +180 h) ve ICON-EU-EPS (+120 h): ikosahedral, dosya ~14–58 MB (bz2). Üye sayıları **doğrulanmadı**.
- Dosyalar bz2 + (EPS için) ızgara tanım dosyası gerektirir → sunucu tarafı. 8–16 gün için ICON verisi **yoktur**.

### ECCC GEM
- GEPS: 20 pertürbe + 1 kontrol, 0.5°, 00/12Z, 16 gün (pazartesi/perşembe 00Z 39 gün). Dosya/değişken/adım başına ~3.5 MB (küresel, tüm üyeler) → sunucu tarafı.
- GDPS: deterministik, 0.15°, 10 gün.
- MSC kullanım politikası sayfası okunmadı; lisans sürümü sayfada 2.1 / 2.1.1 olarak tutarsız. Üretime almadan önce okunacak.
- Atıf: "Data Source: Environment and Climate Change Canada" + lisans bağlantısı.

### Wetterzentrale
- İletişim sayfası: grafik ve veriler **ticari olmayan** projelerde "www.wetterzentrale.de" kaynağıyla ücretsiz; ticari projeler için başvuru; CC BY-NC 4.0.
- Yazılı izin yok → görsel kopyalama, kazıma, gizli endpoint, OCR, veri dağıtımı **yapılmaz**. Uygulamaya bağlantı eklemek de ayrıca değerlendirilecek (Pofuduk ücretsiz ve reklamsız olsa da).
- Yöntem (yardım sayfası): `AVG` ensemble ortalaması · `SPR` üyelerin standart sapması · `SPAG` tüm üyelerin çizgileri · `Pxx` tek pertürbe üye · `C00` kontrol · `OP` yüksek çözünürlüklü ana tahmin. Yeni çalıştırmanın başında yalnız birkaç adım vardır; tam olanı beklemek ya da öncekini kullanmak gerekir.
- URL parametreleri (örnekten yorum): `geoid` konum kimliği, `model` model, `var` grafik değişkeni (2 = 850 hPa sıcaklığı), `run` çalıştırma saati, `lid` görünüm (`ENS`), `bw` arka plan. Konum için **kullanılmaz** (koordinat bazlı çalışıyoruz).

## 2. Mimari kararlar

1. **Kod `PofudukCore/LongRange/` içinde** — saf Foundation, Windows'ta test edilir. Yeni bağımlılık yok.
2. **GRIB2 çözümü kendi küçük çözücümüzle**: yalnız gereken şablonlar (ızgara 3.0, ürün 4.1/4.11, paketleme 5.0, bitmap). Tanınmayan şablon hata verir; tahmin yürütülmez. Üye kimliği ve pencere mesajın içinden okunur, dosya adına güvenilmez. Eccodes/wgrib2 bağımlılığı alınmadı (iOS ve Windows).
3. **Değişken kimliği tam eşleşmeli** (disiplin, kategori, numara, seviye türü, seviye): 850 hPa asla 2 m yerine geçemez.
4. **Tamamlanma denetimi**: dizin listesinde 31 üyenin istenen tüm adımlarının `.idx` dosyası olmalı. Eksikse bir önceki çalıştırmaya düşülür ve rapor bunu söyler.
5. **Üretim: önceden işlenmiş veri, GitHub Actions** (karar 2026-11-30) — telefondan doğrudan çekmek uygun değil: 31 üye × 64 adım ≈ 2000 istek (60/dk ile ~33 dk) ve her kullanıcı aynı yükü NOAA'ya bindirirdi. Bkz. §2a.
   - Kurulmadı: ASP.NET Core Minimal API (barındırma maliyeti/işletimi). Open-Meteo ensemble API (ücretsiz katman yalnız ticari olmayan kullanım, onay e-postası bekliyor; resmî kaynak değil).
   - ECMWF/ICON/GEM (Aşama 4) aynı işe eklenebilir; CCSDS/ikosahedral/bz2 çözümü orada gerekecek.
6. **LLM yok**; hesaplar deterministik. Önce yapılandırılmış sonuç, sonra metin.
7. **MGM uyarıları bu modülden ayrı**; model verisinden uyarı üretilmez.

### Katmanlar

```
GFSEnsembleRunResolver ─► GFSEnsembleProvider ─► GRIB2Decoder
                                   │  EnsembleForecast (normalize: °C, mm, üye, pencere, ızgara noktası)
                                   ▼
                          EnsembleAnalysisEngine ─► EnsembleReport (yapılandırılmış) ─► teknik metin raporu
                                   ├─► MeteorologicalInterpretationEngine ─┐
                                   └─► ForecastConfidenceEngine ───────────┴─► LongRangeWeatherSummaryEngine
ForecastModelRegistry + DataLicenseValidator: hangi kaynak kullanılabilir
OpenMeteoElevationProvider ─► ElevationCorrection (analizden önce, yalnız 2 m sıcaklıklar)
LongRangeForecastService ─► LongRangeViewModel ─► LongRangeForecastView (uygulama)
(sonraki) MultiModelConsensus, ses
```

Swift adları (`I` öneki yok): `ForecastProvider`/`EnsembleForecastProvider` (veri + tanım bilgisi), `ForecastRunResolver`, `ForecastRepository` (önbellek, yinelenen isteği birleştirme), `ForecastModelRegistry`, `DataLicenseValidator`. Spec'teki `IMeteorologicalDataProvider` ayrı bir protokol olarak açılmadı: ortak tanım alanları `ForecastProvider.descriptor` içinde.

## 2a. Veri yayını (`.github/workflows/forecast-data.yml`)

- **İptal edildi (2026-12-01):** zamanlama hiç tetiklenmedi (yaklaşık 30 saat, saatlik; yeniden adlandırma da işe yaramadı), iş akışı yalnız elle başlatılıyor; uygulama verisini Open-Meteo'dan alıyor (§4f). Geri getirmek için `forecast-data.yml` başlığındaki not. Önceki karar: saatte bir (:23) + elle başlatma; GitHub zamanlanmış işleri geciktirebildiği ya da düşürebildiği için seyrek yerine sık (2026-12-01; önceki günde 4 kezlik ayar hiç tetiklenmedi). `PofudukForecastJob` en yeni tam çalıştırmayı bulur; yayındaki aynıysa hiçbir şey indirmez (maliyet: ~1,5 dk derleme + birkaç NOMADS dizin listesi), yani yayın sayısı yine günde en fazla 4.
- Bölge 35.5–42.5 K, 25.5–45.0 D (600 hücre, 81 ilin tamamı). Bölge isteği tek noktayla aynı istek sayısını tutar. 60 istek/dk; başarısız dosyalar bir kez daha denenir; %1'den fazlası eksikse yayınlanmaz, önceki veri kalır.
- Çıktı `forecast-data` dalına **tek commit** olarak (her seferinde değiştirilir): `v1/manifest.json`, `v1/cells/<enlem>_<boylam>.json` (°C ve mm × 100 tam sayı, eksik = `null`; `modelElevation` = model yüzeyi, m, isteğe bağlı alan), atıf notu. Yayındaki sıcaklıklar **düzeltilmemiş**tir. `docs/` ve GitHub Pages ayarına dokunulmaz.
- İstemci `PublishedEnsembleProvider` + `CachedEnsembleForecastRepository`: `manifest.json` ve tek hücre. Yayın kapsamı dışı → yedek kaynak (§4f, 2026-12-28), yedek yoksa "kapsam dışı"; yayın durursa rapor 18 saatten sonra "veri eski" der.
- Sınırlar: GitHub cron'u gecikebilir; public repoda 60 gün hareketsizlikte zamanlama durur; raw dosya sunumu CDN hizmeti değildir (GitHub aşırı bant genişliğini kısabilir); eski commit'ler GitHub temizleyene kadar sunucuda yer tutar → repo boyutu izlenmeli, büyürse ayrı veri reposuna taşınmalı. NOAA, GitHub koşucusundan gelen istekleri ilk çalıştırmada kabul etti (2026-11-30); bunun süreceği garanti değil.
- Gizlilik: GitHub, istenen hücreyi (~55 km) ve IP'yi görür. Modül uygulamaya eklenince PRIVACY.md güncellenecek.

## 3. Hesap kuralları

- İstatistikler yalnız geçerli üyelerden: ortalama, medyan, standart sapma (n'e bölünür), min–max, P10/25/50/75/90 (doğrusal ara değer; en az **20** geçerli üye), en az **10** üye yoksa "yetersiz veri".
- **Yağış olasılığı** = günlük toplamı eşiği (varsayılan 0.1 mm; ayrıca 1 mm) geçen üye / geçerli üye × 100. Ortalamadan türetilmez.
- Gün penceresi: başlangıcı o yerel güne düşen 6 saatlik pencereler (İstanbul'da 03:00 → ertesi gün 03:00). 850 hPa: o yerel güne düşen anlık değerlerin ortalaması. Bir üyenin günde 4 penceresi yoksa o üye o gün için geçersiz; günün tamamı eksikse "kısmi gün" yazılır.
- Dönemler: 1–3 gün, 4–7 gün, 8–16 "Uzun Vadeli Hava Eğilimi". Spread bir doğruluk yüzdesi değildir.
- Senaryo ayrışması (yapılandırılabilir): 2 m en yüksek sıcaklık std ≥ 3 °C veya yağış olasılığı %30–70 aralığında.
- Eski veri: çalıştırma referans zamanı 18 saatten eskiyse işaretlenir.
- Bitmiş pencereler analize girmez; bugün o zaman "kısmi gün" olur.
- Izgara: en yakın 0.5° nokta (~55 km) raporda yazılır; mahalle hassasiyeti ima edilmez. Yükseklik farkı ayrıca düzeltilir (aşağıda).
- Birim: K → °C, kg/m² → mm. Fiziksel aralık dışı değer reddedilir.
- **Yükseklik düzeltmesi:** her üyenin 2 m sıcaklığına (anlık, en yüksek, en düşük) (model yüzeyi − konum yüksekliği) × 6,5 °C/km eklenir. Model yüzeyi GEFS `HGT:surface` (çalıştırma başına tek ek dosya, kontrol üyesi f000); konum yüksekliği Open-Meteo/Copernicus DEM. 850 hPa ve yağışa dokunulmaz. İkisinden biri yoksa düzeltme yapılmaz ve rapor bunu söyler. Terselme, deniz ve vadi etkilerini yakalamaz.

### Yorum, uyum ve özet (eşikler yapılandırılabilir)

- **Yağış sinyali ≥1 mm payından** (0.1 mm payı neredeyse hep %100'e yakın): ≥%60 "bekleniyor", %30–59 "ihtimal", altı "yok"; üyelerin ≥%60'ı yalnız iz gösteriyorsa "hafif çisenti olabilir". Miktar = günlük medyan (<5 az, 5–20 orta, ≥20 mm bol); 6 saatlik veriden **şiddet çıkarılmaz**.
- Saat: bir pencerede üyelerin ≥%50'si ≥1 mm ise "sabah/öğle/akşam/gece"; yağışlı günde böyle pencere yoksa "saati net değil".
- Sıcaklık: yalnız tam günler. Eğilim = ilk ve son iki günün ortalama farkı ≥2 °C; ani değişim = art arda iki günde ≥4 °C (1–7. gün); 850 hPa'da 2 günde ≥5 °C = hava kütlesi değişimi (derece söylenmez).
- 4–7. güne göre "yağış artıyor/azalıyor": pay farkı ≥25 puan ve düşük olan dönem %60'ın altında.
- Senaryo uyumu (dönem bazında, yüzde yok): günlük en yükseğin ortalama std'si <1.5 uyumlu, <3 kısmi, üstü önemli; yağışta "bölünmüş" (%30–70) gün payı ≤1/3, ≤2/3, üstü. Kötü olan geçerli. 8–16 en iyi "kısmi"; eski/önbellek veri veya üyelerin <%80'i bir kademe düşürür; <10 üye "yetersiz".
- Modeller arası uyum tek model olduğu sürece "yetersiz veri".
- Metin: "%" ve "°" kullanılmaz (seslendirmeye hazır); mevsim normali, rüzgâr, nem, basınç, kar türü hakkında iddia yok; 8–16 gün gün gün anlatılmaz. Kıyafet cümlesi mevcut `ClothingRecommendationEngine` kuralından, 2 m en düşük sıcaklıkla.

## 4. Çalıştırma ve testler

```powershell
.\scripts\pofuduk.cmd Istanbul --uzun
```

Çıktı sade Türkçe özettir; `--teknik` sayısal raporu da ekler, `--ses` okur. `--gun 1…16` ufku kısaltır. İlk indirme 60 istek/dk ile 16 gün için ~35 dk sürer; sonrası önbellekten gelir (`%TEMP%\pofuduk-longrange`). Yarıda kesilen indirme baştan başlar.

Yayınlanmış veriden (iş bir kez çalıştıktan sonra, 2 istek):

```powershell
.\scripts\pofuduk.cmd Istanbul --uzun --kaynak github
```

Doğrudan modda NOAA'ya yalnız 0.5° ızgara noktası çevresi gönderilir (kullanıcının tam konumu değil). Yükseklik için Open-Meteo'ya ~1 km'ye yuvarlanmış koordinat gider.

Testler ağ kullanmaz: gerçek GEFS yanıtlarından iki sabit GRIB2 örneği + sentetik mesaj üreticisi (`LongRangeFixtures`). Şartname senaryoları:

| Kapsanan | Henüz değil (ilgili aşamada) |
|---|---|
| 1 tümü yağışlı · 2 hiçbiri · 3 yüksek ayrışma · 4 sürekli soğuma · 6 yağış zamanında uyuşmazlık (üyeler arası) · 7 eksik run · 8 rüzgâr yok (raporda söylenir) · 9 eksik yağış · 10 yanlış birim · 11 850/yüzey · 12 ufuk dışı · 13 ızgara eşleme · 14 zaman dilimi · 15 eski veri · 16/18/19 model erişilemez / ECMWF, ICON yok · 17 az üye · 20 Wetterzentrale izni | 5 GFS–ECMWF farkı ve 6'nın modeller arası hali (Aşama 4) |

## 4a. İlk kilometre taşı sonucu (2026-11-30, İstanbul 41.0 K 29.0 D)

- 06Z çalıştırması: 31/31 üye, 1984/1984 dosya, hatasız (~33 dk). 12Z henüz yayımlanmamıştı ve raporda belirtildi.
- Bağımsız kontrol: NCEP'in `geavg` dosyası, +24/120/240/384 h, 2 m, 850 hPa, yağış. **30 pertürbe üyenin** ortalaması 12 noktanın hepsinde 0.033 (°C/mm) içinde eşleşti. Pofuduk kontrol üyesini de sayar (31 üye); bu yüzden fark 0.21 °C'ye kadar çıkabilir. Yayılım `gespr` ile yakın (0.17 °C içinde).
- Yayın zinciri yerelde: 24 h Türkiye bölgesi 124 istekle ~2 dk, 600 hücre, hata yok; İstanbul hücresindeki 620 değer doğrudan çalıştırmayla ±0.005 aynı; uygulama tarafı 2 istekle aynı raporu üretti; aynı çalıştırmada ikinci kez yazmadı.
- Boyut (16 gün, tahmin): hücre ~40 kB (sıkıştırılmış ~17 kB); yayın başına ~24 MB (sıkıştırılmış ~10 MB), günde 4 yayın ~40 MB eski nesne → repo boyutu izlenmeli (azaltma: günde 2 yayın veya ayrı veri reposu).
- GitHub'da ilk yayın (elle başlatma, run 46438780399): Linux derlemesi sorunsuz, 34 dk, 600 hücre, 384 h, 0 başarısız dosya. İstanbul hücresi 16.8 kB (gzip) iniyor; yayından üretilen rapor doğrudan NOAA raporuyla aynı.
- İkinci elle yayın (2026-11-30, run 46490280081, `9d4ea49`): Linux derlemesi sorunsuz, 34 dk, 12Z, 600 hücre, 0 başarısız dosya; yayından özet raporu üretildi. İlk zamanlanmış çalışma (18:45 UTC) 19:37 UTC itibarıyla **tetiklenmemişti**; iş etkin, cron ayarı doğru. Zamanlama henüz doğrulanmadı.
- 2026-12-01 05:03 UTC kontrolü: 00:45 UTC çalışması da tetiklenmedi; depoda `schedule` olaylı hiç çalışma yok. GitHub belgeleri zamanlanmış işlerin yoğunlukta gecikebileceğini ya da düşebileceğini söylüyor; neden bu mu, bilinmiyor.
- Üçüncü elle yayın (2026-12-01, run 46580798560, `ef415cc`): 34 dk, 18Z, 600 hücre, 0 başarısız dosya. Zamanlama saatliğe çevrildi (`ceef18f`); 05:47 UTC itibarıyla `schedule` çalışması henüz görülmedi.
- Gözlem: 0.1 mm eşiğinde GEFS neredeyse her gün %100'e yakın olasılık veriyor (hafif çisenti eğilimi olabilir). Kullanıcı metninde (Aşama 6) ≥1 mm olasılığı ve miktar öne çıkarılmalı.

## 4b. Yükseklik düzeltmesi (2026-11-30)

Sorun: model yüzeyi (GEFS `HGT:surface`) şehirden çok farklı olabiliyor (şehir / model, m: Mersin 9/1062, Antalya 55/725, Trabzon 47/571, Rize 60/436, Muğla 714/459, İstanbul 36/56). Kural §3'te.

Doğrulama: 12Z çalıştırması, işin yereldeki 3 günlük yayını (600 hücre, 0 hata); konsol akışı Antalya ve Muğla için uçtan uca çalıştı.

| Karşılaştırma | Düzeltmesiz | Düzeltmeli |
|---|---|---|
| Open-Meteo tahmininden ortalama mutlak fark (14 şehir, 1–2 Aralık en yüksek/en düşük, 56 değer) | 2.90 °C | 1.44 °C |
| Havaalanı ölçümleri (METAR, yalnız 18Z, 18 ölçüm): ortalama mutlak hata / sapma | 1.45 / −1.06 | 1.05 / −0.07 |

- Open-Meteo farkı şehir bazında: Mersin 7.3→0.5, Antalya 8.2→3.8, Trabzon 4.4→1.2, Erzurum 4.4→3.1; **kötüleşen:** Muğla 0.9→1.8, Kars 0.8→1.1.
- Sınır: tek çalıştırma, tek akşam; Open-Meteo gözlem değil, başka bir tahmin.
- Antalya'da kalan fark: en yakın ızgara noktası dağda. "Yüksekliği en yakın komşuyu seç" denendi: Antalya 0.6'ya iniyor ama Muğla 4.1'e, Mersin 1.8'e çıkıyor; genel ortalama 1.44→1.35. Uygulanmadı.
- Yayında doğrulandı (2026-12-01, run 46580798560, 18Z): hücrelerde `modelElevation` var (6 hücrede yerel yayındaki değerlerle aynı); yayından üretilen Antalya raporu model 725 m / konum 54 m ile +4,4 °C uyguluyor. Doğruluk karşılaştırması bu çalıştırmayla yinelenmedi.

## 4c. Uygulama ekranı (2026-12-01, Aşama 7)

- Ana ekranda "Önümüzdeki Günlerde Hava Nasıl?" kartı → `LongRangeForecastView`. Konum, ana ekranda gösterilen yerdir.
- İçerik: özet bölümleri, sıcaklık (ortanca + P10–P90) ve ≥1 mm senaryo payı grafikleri, senaryo uyumu, "Meteorolojik Detaylar" (SPAG, PXX seçimi, AVG, SPR, 850 hPa), kaynaklar. Kısmi günlerin sıcaklığı grafiğe konmaz.
- **Spec'ten sapma:** kart açıklaması "Farklı meteoroloji modellerini karşılaştırıp…" yazılmadı, çünkü tek model var: "Gelecek günleri farklı senaryolarla birlikte inceleyelim." Rüzgâr ve basınç grafiği yok (veri yok).
- Demo modu: `DemoEnsembleProvider` (sentetik), ağ yok, gerçek kaynak adı yazılmaz.
- "Verilerimi sil" uzun vadeli önbelleği ve yükseklikleri siler.
- Atıf: Copernicus lisansı (WorldDEM™-90, md. 6b metni ve 6c sorumluluk reddi) ekranda ve Ayarlar'da; Open-Meteo ve CC BY 4.0 bağlantıları. Metin, lisans PDF'ini okuyan araştırma yardımcısının aktarımıdır: yayından önce PDF ile bir kez daha karşılaştırılmalı.
- Yayından önce: (Open-Meteo'nun "ücretsiz, reklamsız uygulama ticari olmayan kullanım sayılır mı" yanıtı 2026-12-02'de olumlu geldi); `docs/gizlilik.html` ve `docs/destek.html` Open-Meteo'yu tahmin için de anmalı; cihazda deneme. 1.0.x için acil düzeltme gerekirse `main` artık bu ekranı içerir.

## 4d. Sesli anlatım (Aşama 8)

- Giriş yolları: uzun vadeli ekranda "Pofuduk anlatsın" düğmesi (ekranı kapatır, altyazı ana ekranda) ve ana ekranda "Detaylı hava analizini anlat." sorusu (yazılı ya da sesli; öneri çipi de var). Soru çözümleyicide yeni konu `.longRange`; yalnız açık ifadeler ("detaylı hava analizi", "uzun vadeli", "önümüzdeki günlerde hava…"), "Önümüzdeki günlerde yağmur var mı?" hâlâ yağış sorusudur.
- `LongRangeNarration` (çekirdek): raporun cümlelerini bölümlere ayırır, her bölüm kendi başlığıyla başlar: genel görünüm, ilk üç gün, 4–7. gün, uzun vadeli eğilim, belirsizlik, öneriler. Kaynak bölümü okunmaz (ekranda kalır). Örnek veride ilk cümle "Örnek veri — gerçek tahmin değil."; eski veri uyarısı genel görünümün içinde. Metin dışında hiçbir şey eklenmez.
- Bölümler `Briefing.followUps` ile taşınır; ana ekran modeli bir bölümün son cümlesi bitince 1 sn sonra sonrakini okutur. Durdurma, yeni soru, yeniden yükleme, mikrofon ve sesi kapatma sırayı iptal eder. Ses kapalıysa ya da Türkçe ses yoksa tüm metin tek seferde gösterilir. "Tekrar dinle" yalnız o anki bölümü yineler. Sohbet geçmişi ve "Tüm metin" okunan her şeyi içerir.
- Rüzgâr: şartname rüzgâr ve atmosferik değişimleri sayar; veride rüzgâr olmadığı için anlatım yalnız "rüzgâr, nem, basınç ve kar bilgisi yok" der (testle güvence altında).
- Gerçek Türkçe sesle dinleme cihazda denenmedi.
## 4e. Kar, rüzgâr, nem, basınç (2026-12-01)

- **Veri var:** NOAA GEFS 0.5° `pgrb2a` dosyalarında (şu an indirdiğimiz dosyalar) bunlar bulunuyor; 2026-12-01 12Z `gep01 f024` `.idx` listesinden okundu: `RH:2 m above ground`, `UGRD`/`VGRD:10 m above ground`, `PRMSL:mean sea level`, `CSNOW:surface` (pencere ortalaması: yağışın kar olduğu pay), `SNOD:surface` (yerdeki kar kalınlığı, m). Rüzgâr hamlesi yok. Aynı süzgeç isteğine eklenir; **istek sayısı artmaz**, yalnız her yanıt büyür.
- **Aşama 1 (veri, çekirdek):** `ForecastVariable` +6: `relativeHumidity2m`, `windU10m`, `windV10m`, `seaLevelPressure` (hPa), `snowFraction` (0…1, pencereli), `snowDepth` (m). GRIB eşlemesi parametre + seviye + pencere türüne bakar (850 hPa rüzgâr ya da yüzey basıncı yenilerin yerine geçemez); birimler çevrilir (Pa→hPa), mantıksız değer reddedilir, nem en çok 100'e kırpılır. `ForecastVariable.isOptional` / `plausibleRange`.
- **Yayın biçimi:** şema 1 kalır. Yeni değişkenler isteğe bağlıdır: eski yayınlanmış hücre okunur, yeni değerler eksik sayılır (sıfır değil). Hiç değeri olmayan isteğe bağlı değişken dosyaya yazılmaz. Basınç onda bir hPa, diğerleri yüzde bir birim olarak saklanır.
- **Aşama 2 (analiz ve metin, çekirdek):** her gün için: kar ihtimali (üye başına kar suyu = pencere yağışı × kar payı, eşik 0,2 mm su; olasılık üye sayısından), yerdeki kar kalınlığı (günün son değeri, medyan), rüzgâr (günün en yüksek 6 saatlik hızı, medyan; ortalama yön yalnız ortalama rüzgâr ≥ 1 m/s ise), günlük ortalama nem ve basınç. Yorumda kar işareti yağışla aynı sınırlarla (≥60 olası, ≥30 mümkün), rüzgâr sınıfları 20/40/60 km/sa, basınç değişimi 3 gün içinde ≥6 hPa.
- **Metin:** yeni bölümler "Rüzgâr" ve "Önemli atmosferik değişimler" (ekranda kart, anlatımda bölüm). Kar günleri genel görünümde, ilk üç günde, 4–7. günde, uzun vadede ve önerilerde anılır. Yağışın çoğu kar ise miktar **yazılmaz** (su milimetresi kar milimetresi sanılır); karışıksa "yağışın bir kısmı kar". Kalınlık "modelin yerde gösterdiği santimetre" diye söylenir. Basınç değişimine "tek başına yağış ya da rüzgâr anlamına gelmez" eklenir. Rüzgâr hamlesi olmadığı için rüzgâr bölümü bunu söyler. "Veri yok" cümlesi yalnız gerçekten eksik olanı sayar (kar verisi varsa "yağmur mu kar mı söyleyemiyorum" cümlesi çıkmaz).
- **Aşama 1'de kaçan hata (düzeltildi):** üye eksikliği tüm değişkenlere bakıyordu; yeni isteğe bağlı değişkenler eksik olunca (eski yayın, deniz noktasında kar kalınlığı) her üye "eksik verili" sayılır ve rapor "31 senaryonun verisi eksik" derdi. Artık yalnız zorunlu değişkenlere bakılır.
- **Yapıldı (2026-12-02, yerelde, CI'da henüz yok):** rüzgâr ve basınç grafikleri: çizgi senaryoların orta değeri (rüzgâr: günün en kuvvetli rüzgârı, km/sa; basınç: günlük ortalama, hPa), gölgeli alan yüzde 80 aralığı; kısmi günde rüzgâr yok. Open-Meteo verisiyle de dolu. Kar için de iki grafik var: kar olasılığı (o gün kar yağışı gösteren senaryo payı, sütunlar) ve kar kalınlığı (cm, orta değer ve yüzde 80 bandı); yalnız bir senaryoda kar varsa (kalınlık: orta değer en az 1 cm ise) çizilir, kar bilgisi olan ama karsız bir kaynakta boş grafik çıkmaz. Karlı örnek: demo senaryosu `snowy` uzun vadeli ekranda da soğuk, iki karlı dönemli örnek veri verir ("Örnek veri — gerçek tahmin değil" etiketiyle). Gerçek kar verisi kaynağı: Open-Meteo'nun GEFS'inde güvenilir kar yok; kar ECMWF IFS'ten alınır (§4f, 2026-12-02).
- **Nem grafiği (2026-12-02, yerelde, iOS CI'da henüz yok):** nem verisi ve analizi (günlük ortalama bağıl nem, "hava nemli/kuru" cümlesi: ≥%85 / ≤%40) zaten vardı; eksik olan ekrandı. `LongRangeChartDay.humidity` ve `humidityRange` (senaryoların günlük ortalama nemlerinin orta değeri ve P10–P90), kısmi günde yok (kalan birkaç saat, çoğu zaman nemli gece, günün ortalaması değildir). Uygulamada rüzgâr ve basınç gibi `TrendChartCard` ile "Nem grafiği (%)"; açıklama nemin tek başına yağış anlamına gelmediğini söyler. GEFS dosyaları, Open-Meteo ve örnek veri nemi taşır; ECMWF isteğine nem eklenmedi (ikinci model yalnız kar ve karşılaştırma için). Aynı değişiklikte: senaryo uyumu kartındaki "farklı modeller henüz karşılaştırılmıyor" cümlesi, iki model karşılaştırması geldikten sonra yanlıştı; artık `LongRangeAnalysis.agreementNote` karşılaştırma varsa "yalnız NOAA'nın kendi senaryolarının uyumu gösteriliyor, iki modelin karşılaştırması ayrıntılarda" der. Eşleme sentetik GRIB ile test edildi ve iki gerçek NOAA dosyasıyla (gep01 f024, gec00 f006; 2026-12-01 12Z; İstanbul çevresi 3×3 nokta; her biri ~2,8 KB) doğrulandı: 14 mesajın hepsi çözülüyor, altı yeni değişken eşleniyor, 850 hPa fazlalıkları yok sayılıyor, değerler makul (kuzeydoğudan ~8 m/s rüzgâr, ~1025 hPa, ~%80 nem, kar payı 0; deniz noktalarında kar kalınlığı yok). Sıfırdan büyük gerçek bir kar değeri henüz görülmedi. Yayındaki veri bu değişkenleri içermiyor: veri işi yeni kodla yeniden çalışmalı.
- **Sınırlar:** ~50 km ızgara; kar kalınlığı modelin kara yüzeyinden gelir, dağ/şehir ölçeğini yansıtmaz. Karın "kaç cm" olacağı yağıştan çıkarılmaz (varsayım olur).
## 4f. Veri kaynağı için B planı (2026-12-01)

Sorun: telefon veriyi tek yoldan alıyor (GitHub iş akışı → `forecast-data` dalı → `raw.githubusercontent.com`) ve o iş akışının zamanlanmış çalışması şimdiye kadar hiç başlamadı. Üç katman, bu sırayla:

1. **Telefon yedeği + eski veri kuralı.** Yapıldı: 72 saatten eski veri (telefondaki kopya da) gösterilmez, `LongRangeForecastService.maximumRunAge` / `LongRangeError.tooOld`; uyarı 18 saatten başlar (değişmedi). Yapıldı, anahtar kapalı: Open-Meteo topluluk API'si ile aynı NOAA GEFS'i (0,5°, 31 üye, 35 gün) yedek kaynak olarak okumak (aynı API ECMWF IFS, ICON ve GEM topluluklarını da sunuyor: ileride çoklu model için kendi GRIB hattımıza alternatif). Kısıtlar (resmî belge ve şartlar, 2026-12-01): ücretsiz kullanım yalnız ticari olmayan amaçlar için, günde 10 bin çağrıdan az, CC BY 4.0 atfı; "ücretsiz ve reklamsız uygulama ticari olmayan sayılır mı" sorusu yayın kontrol listesinde açık ve burayı da kapsıyor, onaylanana kadar kapalı bir anahtarla gelir; soru 2026-12-01'de Open-Meteo'ya e-postayla soruldu, yanıt bekleniyor. Yedek veride atıf (Open-Meteo, CC BY 4.0) ve yükseklik (Open-Meteo sıcaklığı kendisi yüksekliğe göre düzeltir; bizimki ikinci düzeltme olmamalı) ayrı ele alınacak. Yanıt biçimi gerçek örneklerle doğrulanmadan ayrıştırıcı yazılmaz.
   - **Gerçek örnek sorgular (2026-12-01, kullanıcı onayıyla, toplam 76 KB):** model kimliği `ncep_gefs05` (ECMWF: `ecmwf_ifs025`; birden çok model istenince anahtarlara model adı eklenir). Yanıt: saatlik, UTC, her değişken için kontrol üye `degisken` ve `degisken_member01…30`; birimler `hourly_units` içinde; yanıtta **model çalıştırması zamanı yok**. Aynı saat için NOAA dosyamızla karşılaştırma (İstanbul): sıcaklık 7,0 / 6,6; nem 74 / 75; basınç 1027,5 / 1028,4; rüzgâr 32 km/sa 36° / 35 km/sa 35°; 6 saatlik yağış 1,38 / 0,99 mm: aynı model, küçük hücre/ara değer farkları.
   - **Kar yedekte yok:** Open-Meteo'nun `snowfall` değeri gerçek yanıtta +4…+8 °C'de bile yağışın %8–10'u (31 üyenin 30'u bir günde ≥0,2 mm kar suyu verirdi). Bu, olmayan karı "olası" yaptırırdı; kar serileri bilerek boş bırakıldı ve rapor "kar bilgisi yok" der. 850 hPa sıcaklığı da bu istekte yok (boş, hava kütlesi cümlesi çıkmaz).
   - **Yazıldı (çekirdek, `OpenMeteoEnsemble`):** adres ve gün sayısı; yanıtı 6 saatlik pencerelere çeviren okuyucu (yağış toplanır, sıcaklık uçları alınır, rüzgâr hız+yönden bileşenlere, nem 100'e kırpılır); birim, UTC, ardışık saat ve makul değer denetimi; eksik saat eksik değer olur, sıfır olmaz. Rapor kaynağı (`provenance`) atıf, yükseklik cümlesi (Open-Meteo kendisi düzeltir; ikinci düzeltme yok) ile anılır ("yedek kaynağı kullandım" uyarısı 2026-12-02'de kaldırıldı: kaynak artık sürekli kullanılıyor, "kar bilgisi yok" cümlesi veriden gelmeye devam ediyor); kaynaklar kartında Open-Meteo ve CC BY 4.0 bağlantıları.
   - **Çalıştırma zamanı (doğrulandı, 2026-12-01, kullanıcı onayıyla tek küçük istek):** `https://ensemble-api.open-meteo.com/data/ncep_gefs05/static/meta.json` içinde `last_run_initialisation_time` (Unix saniyesi; o gün 06.00 UTC) model çalıştırmasının başlangıcını verir; çalıştırmalar 6 saatte bir başlar, değer 6 saatin katı değilse reddedilir.
   - **Yazıldı (`OpenMeteoEnsembleProvider`, `LongRangeForecastService`):** sağlayıcı önce durum dosyasını, sonra verileri, sonra durum dosyasını yine okur; çalıştırma arada değiştiyse veri yanlış çalıştırma adıyla gösterilmesin diye hata verir (429 → `rateLimited`, diğer hatalar → `network`). Servis: ana veri hiç alınamazsa yedek devreye girer; ana veri eskiyse (18 saat) ya da yalnız cihazdaki eski kopya varsa ve yedeğin çalıştırması daha yeniyse yedek kullanılır, aksi halde ana veri kalır; ikisi de yoksa ana kaynağın hatası gösterilir; ana veri "kapsam dışı" derse de yedek denenir (2026-12-28; önceden denenmiyordu, yurt dışında rapor hiç açılmıyordu) ve o da başarısızsa yedeğin hatası gösterilir. Yedek ayrı bir önbellek klasörüne (`open-meteo`) yazılır; "Verilerimi sil" onu da siler; yedek veride yükseklik düzeltmesi istenmez.
   - **Canlı deneme (2026-12-01 20:58 UTC, kullanıcı onayıyla, `OpenMeteoLiveTests`, `POFUDUK_LIVE_TESTS=1` ile açılan test):** gerçek API'ye 3 istek (durum 595 B, veri 365 KB çözülmüş, durum 595 B); çalıştırma 12Z; 31 üye; 16 günün hepsinde sıcaklık ve yağış var (ilk gün kısmi); rapor bölümleri tam. İstanbul: en yüksek 5–9 °C, en düşük 3–7 °C, yağış olasılığı 10. günden sonra %39–61. Bu, akışın uçtan uca çalıştığını gösterir; uzak günlerin doğruluğunu (yağış olasılığı iklim ortalamasının biraz üstünde görünüyor) göstermez.
   - **Anahtar açık (2026-12-01, kullanıcı kararı):** `DependencyContainer.usesOpenMeteoBackup = true`. Zamanlanmış yayın hiç çalışmadığı için yayındaki veri eski kalıyor ve pratikte ekran Open-Meteo'dan besleniyor. Sonuçları: kar bilgisi ve 850 hPa hava kütlesi cümlesi yok (yedek kaynakta yok); elle başlatılan veri işinin verisi (kar dahil) yalnız 18 saatten tazeyken kullanılır. Açık: Open-Meteo'nun ticari olmayan kullanım yanıtı (hayırsa anahtar `false`'a döner), `docs/gizlilik.html`, `docs/destek.html` ve App Store gizlilik cevaplarında Open-Meteo'nun tahmin için de anılması.
   - **Kar için ECMWF IFS (2026-12-02, kullanıcı onayıyla 7 küçük istek: 5 veri, 2 durum dosyası; çekirdekte yapıldı, iOS CI'da henüz yok):** GEFS yedeğinde güvenilir kar olmadığı için kar ayrı bir istekle `ecmwf_ifs025` topluluğundan alınır (0,25°, kontrol + 50 üye; veri ~14,5 güne kadar, 15. gün boş). Ölçüm (7 gün, Erzurum ve İstanbul; gözlemle karşılaştırılmadı, yalnız modelin kendi tutarlılığı): IFS'te 0 °C altında yağışın %95–98'i kar; İstanbul'da 0…2 °C'de %87, 2…4 °C'de %26, 4 °C ve üstünde ~%0. GEFS'te Erzurum'da 0 °C altında %96 (ılık havadaki yalancı kar İstanbul'da eski ölçümdür, bugün yeniden ölçülmedi). Kar kalınlığı iki model arasında yaklaşık 2 kat ayrışıyor (Erzurum'da en çok 65 / 33 cm).
   - **Tasarım:** ana raporun üyeleri ile IFS üyeleri aynı değildir, üye bazında karıştırılmaz. IFS kendi başına bir tahmin olarak (yağış, kar payı = kar suyu ÷ yağış, kar kalınlığı; kar suyu = kar cm × 10/7) `OpenMeteoECMWF` ile okunur, aynı motorla çözülür ve yalnız günlük kar istatistikleri rapora alınır (`LongRangeForecastService.addingSecondModel`). Yalnız raporun kendi karı yoksa ve IFS çalıştırması 36 saatten tazeyse; pencere sayısı ana günle eşit olmayan gün karsız kalır ve rapor "Kar bilgisi yalnızca N. güne kadar var." der. Kar, kendi modelinin yağışıyla kıyaslanır (`EnsembleSnow.precipitationMedian`): ana modelin yağışıyla kıyaslamak iki modeli karıştırırdı. Rapor iki modele dayandığını, ızgaraları (kar ~28, rüzgâr ~56 km) ve ECMWF atfını (CC BY 4.0, Open-Meteo üzerinden) söyler. İstek sayısı: rapor başına GEFS için 3 + IFS için 3 (16 günlük istek 14 günden uzun olduğu için çağrı ağırlığı artar). Anahtar `DependencyContainer.usesOpenMeteoECMWF = true`; Open-Meteo "hayır" derse bu ve `usesOpenMeteoBackup` `false` olur. Gerçek yanıtla (Erzurum, 16 gün, 51 üye) elle doğrulandı: 58 adım dolu, 2 boş; kar kalınlığı 4–17 cm; kar olasılığı %25–98. IFS'in 06/18 çalıştırmalarının tam 15 güne ulaşıp ulaşmadığı doğrulanmadı (ECMWF'nin açık verisinde bunlar kısa olabilir); ulaşmazsa rapor "yalnızca N. güne kadar" der.
   - **Model karşılaştırması (2026-12-02, çekirdekte yapıldı, iOS CI'da henüz yok):** ECMWF isteğine `temperature_2m` eklendi (4 değişken, hâlâ tek istek); pencere uçları GEFS'inkiyle aynı (7 saat). `ModelComparisonEngine` iki raporun ortak tam günlerini (kısmi gün ve pencere sayısı eşit olmayan gün atlanır; en az 3 gün) günlük en yüksek/en düşük sıcaklık medyanı ve yağış olasılığı (≥1 mm olan üye payı) ile karşılaştırır. Sıcaklık: dönemlere göre (ilk üç gün, 4–7, 8–16) en yüksek sıcaklığın ortalama mutlak farkı; ≤2 °C uyumlu, ≤4 °C biraz ayrışıyor, üstü belirgin biçimde ayrışıyor. Yağış: biri ≥%60 (olası), diğeri <%30 ise o gün "ayrışıyor"; hiç ayrışan yoksa "genel olarak aynı yönde". Cümleler "Tahmin güvenilirliği" bölümüne (dolayısıyla sesli anlatıma) girer; "Meteorolojik Detaylar"daki "Model karşılaştırması" aynı cümleleri gösterir. İkinci model artık her raporda alınır (kar eksik değilse yalnız karşılaştırma için; ana modelin karı korunur, `providesSnow=false`); atıf ve "İkinci modelin çalıştırması" kaynaklar kartında. Hangi modelin haklı olduğunu söylemez. Önbellek klasörü `open-meteo-ecmwf` (build 20'nin `open-meteo-snow` kopyalarında sıcaklık yok). Adlar: `OpenMeteoECMWF`, `EnsembleSecondModel`, `DependencyContainer.usesOpenMeteoECMWF`. Doğrulama: gerçek ECMWF yanıtıyla (Erzurum, 7 gün) sıcaklık pencereleri okundu (en yüksek −3,5…1,1 °C, en düşük −9,8…−5,2 °C, makul); GEFS tarafı gerçek yanıtla yan yana konmadı, iki modelin gerçek farkı ilk canlı testte görülecek (`testLiveSnowFromTheEcmwfEnsemble` karşılaştırmayı da basar). Sınırlar: iki model farklı saatlerde başlamış olabilir; sistematik sapma ile gerçek ayrışma ayırt edilmez; gözlemle karşılaştırma yok.
   - **Yakalanan hata (düzeltildi):** Open-Meteo saatlik değerleri ara değerleyerek verir; 6 saatlik yağış toplamı −0,03 mm (GEFS) ve art arda altı saat −0,1 mm olunca −0,6 mm (ECMWF) çıkabiliyor. Doğrulama bunu "yanlış birim" sayıp tüm raporu reddediyordu (GEFS yedeğinde de olabilirdi). Artık −1 mm'ye kadar kuru sayılır, daha düşüğü reddedilir.
   - **Canlı deneme, iki model (2026-12-02 14:05, kullanıcı onayıyla, `testLiveSnowFromTheEcmwfEnsemble`, 6 istek: 2× durum + 2× veri 365/393 KB + 2× durum; sonuç beklendiği gibi):** İstanbul, ECMWF çalıştırması 06Z, 51 üye. 2–15. günler karşılaştırıldı (14 gün; 16. gün ECMWF'de boş, 1. gün kısmi). En yüksek sıcaklıkta fark −2,0…+2,0 °C (GEFS genelde biraz daha ılık); rapor üç dönemde de "uyumlu" (ortalama fark 0,2 / 1,5 / 0,5 °C). Yağışta çatışma yok: en büyük ayrılıklar 3. gün %74 / %31 ve 8. gün %52 / %4 (ikisi de eşiğin altında). Kar olasılığı 5.–7. günlerde %73 / %96 / %51, öteki günlerde ≤%16; kar kalınlığı 0 cm (İstanbul). "İki modele dayanıyor" ve "ikisini karşılaştırdım" cümleleri gerçek raporda çıktı. Bulunan eksik (düzeltildi): "İlk üç gün" dönemi bugün kısmi olduğu için yalnız 2.–3. günleri kapsıyordu; karşılaştırma satırları artık gerçekten karşılaştırılan günleri adlandırır ("2–3. gün", "8–15. gün"), dönemin tüm günleri varsa her zamanki adı ("İlk üç gün", "4–7. gün", "8–16. gün") kalır. Doğruluk gözlemle karşılaştırılmadı.
   - **ICON ve GEM (2026-12-02, kullanıcı onayıyla ~22 küçük istek, `ensemble-api.open-meteo.com`; yalnız veri katmanı, rapora bağlanmadı):**
     - **GEM:** API adı ve veri klasörü `cmc_gem_geps`; durum dosyası var (çalıştırma 00Z, 12 saatte bir, yaklaşık 14 saat sonra hazır), 21 üye (kontrol düz adla, öteki `name_member01…20`), 0,25° (nokta 41,0 / 29,0), 16 gün (384 saat) boşluksuz, 3 saatlik adımdan saatliğe ara değerlenmiş, birimler °C ve mm, negatif yağış yok. Belge: pazartesi ve perşembe çalıştırmaları 39 güne uzanır (biz 16 günle sınırlıyoruz; 14 günden uzun istek birden çok çağrı sayılır). `OpenMeteoComparisonModel` (`.gem` ve `.icon`) + `OpenMeteoComparisonProvider` yazıldı: yalnız sıcaklık ve yağış (kar yok), ECMWF okuyucusunun aynı pencere kuralları; her iki model için testler; kaydedilen gerçek yanıt (İstanbul, 16 gün) çevrimdışı okundu: 16 gün, 21 üye. Karşılaştırma için sıcaklık uçları 3 saatlik değerlerden geldiğinden öteki modellerden biraz ılıman çıkabilir. Atıf: "Data Source: Environment and Climate Change Canada" (ECCC lisansı: ticari kullanım serbest, kurumun onayı ima edilemez; özeti bir yardımcı çıkardı, yayından önce lisans sayfasıyla karşılaştırılmalı).
     - **ICON (çözüldü, ikinci yoklamada):** ICON'un yeni ızgarasında üç ad var. `dwd_icon_seamless_eps` ve `dwd_icon_global_eps` yanıt verir ama durum dosyaları yoktur (404; seamless, öteki ICON modelleriyle karışımdır, ilk saatler başka üye sayısıyla gelebilir). **`dwd_icon_global_eps_native`** hem yanıt verir hem durum dosyası vardır: çalıştırma 2026-12-02 00Z, 12 saatte bir, yaklaşık 6 saat sonra hazır, veri 180 saat (7,5 gün), saatlik (ara değerleme yok), 40 üye (kontrol + `member01…39`), ızgara ICON'un yerel ızgarası (~13 km), birimler °C ve mm, negatif yağış yok. Yalnız bu ad kullanılır. Eski adlar (`dwd_icon_eps`, `_eu_eps`, `_d2_eps`) 2026-10-06'da donmuş, `dwd_icon_eps` geçerli model adı değil (400). Kaydedilen gerçek yanıt (İstanbul, 8 gün) çevrimdışı okundu: 30 pencere, 40 üye; 8. gün kısmi. Atıf (DWD, CC BY 4.0): "Source: Deutscher Wetterdienst" ve işlenmiş veri için "Based on data from Deutscher Wetterdienst"; kurumun onayı ima edilmez.
   - **Çok modelli rapor (2026-12-02, çekirdekte ve uygulamada yapıldı, iOS CI'da henüz yok):** `EnsembleReport.otherModels` ve `otherComparisons` (her biri ana modelle karşılaştırılır; `allComparisons` ECMWF'yi başa koyar). `LongRangeForecastService(comparisonModels:)`: GEM ve ICON aynı anda istenir (ECMWF ile birlikte), başarısız ya da 36 saatten eski çalıştırma ve ortak günü 3'ten az olan model rapora girmez. Metin: tek karşılaştırma varsa eski cümleler değişmez; birden çoksa güvenilirlik bölümü kaç modele dayandığını ve hangilerinin karşılaştırıldığını söyler, her dönem için "en yüksek sıcaklıkta NOAA'ya göre ECMWF uyumlu (ortalama fark 1,0 derece), Kanada GEM biraz ayrışıyor (…)", model başına yağış çatışması, sonunda hepsi uyumluysa "NOAA, ECMWF, Kanada GEM ve Alman ICON birbirine yakın tahminler veriyor", değilse "Modellerin ayrıştığı günlerde tahmine daha temkinli yaklaşmak iyi olur". Dönem başlığı gerçekten karşılaştırılan günleri adlandırır (ICON 7,5 gün: 8–16. dönemde yok). Kaynaklar bölümü her modelin atfını ve çalıştırmasını söyler; kaynak kartında GEM ve ICON bağlantıları, Ayarlar'da ek model satırı. Anahtarlar `DependencyContainer.usesOpenMeteoGEM` ve `usesOpenMeteoICON` (ikisi de açık; ECMWF'nin koşuluyla aynı: Open-Meteo yanıtı olumlu). Rapor başına en çok 12 istek (4 model × durum, veri, durum); istek sınırları kullanıcının IP'sine göredir. Çekirdek 391 test geçti. Canlı deneme (`testLiveSeveralModelsAreComparedWithTheMainOne`, 2026-12-02 akşamı, kullanıcı onayıyla, 12 istek: 8 durum dosyası ve 4 veri yanıtı 366/393/78/84 KB, hepsi beklenen yolda, geçti): İstanbul; GEFS 12Z, ECMWF 06Z, GEM ve ICON 00Z. GEM 2–15. günleri (14 gün), ICON 2–7. günleri (6 gün) karşılaştırdı; en yüksek sıcaklıkta ortalama fark en çok 1,8 °C (hepsi "uyumlu"), GEM 7. ve 8. günlerde NOAA'dan 2,6–2,7 °C soğuk. Yağışta çatışma: ECMWF 1 gün, GEM 2 gün; metin "dört modele dayanıyor", model başına satırlar, çatışma ve "daha temkinli yaklaşmak iyi olur" cümlesiyle çıktı. Güvenilirlik bölümü uzamıştı (sesli okunuşta da), bu yüzden metin kısaltıldı (aynı örnekte model cümleleri 1066 → 712 karakter): dönem başına tek cümle (hepsi uyumluysa "tüm modeller NOAA ile uyumlu (ortalama fark en çok X derece)", değilse yalnız ayrışan model adıyla ve "diğerleri uyumlu"), yağış çatışmaları tek cümlede, "Sıcaklık ve yağışı ayrıca ECMWF, Kanada GEM ve Alman ICON ile karşılaştırdım", sonda "Dört model birbirine yakın tahminler veriyor" ya da temkin cümlesi. `docs/gizlilik.html` ve `docs/destek.html` dört modeli ve atıflarını söyler.
   - **Modellerin çalıştırma saatleri (2026-12-03, kullanıcı önerisiyle, yerelde, iOS CI'da henüz yok):** modeller farklı saatlerde çalışır ve biri öbüründen bir gün geride olabilir (3 Aralık sabahı: GEFS ve ICON 2 Aralık 00Z, GEM 12Z, ECMWF 18Z; Open-Meteo'nun GEFS durum dosyası geri alınmış gibiydi). Ekran başlığı artık her model için ayrı satır gösterir: "NOAA GEFS, 31 senaryo: 2 Aralık 03:00", "ECMWF, 51 senaryo: 2 Aralık 21:00 · eski" ("eski": 18 saatten eski). Çekirdekte `LongRangeAnalysis.modelRuns` (`LongRangeModelRun`: model, üye sayısı, çalıştırma, eski mi, ekrandaki ad); "Güncel olmayan veri" rozeti ana model içindir. Metindeki kaynak satırları zaten her modelin çalıştırmasını söylüyordu.
2. **(Şimdilik bırakıldı, 2026-12-01: zamanlama iptal edildi, ekran Open-Meteo'dan besleniyor; yayınlanmış veri yeniden istenirse geri dönülür.) Barındırma.** `raw.githubusercontent.com` uygulama için süreklilik garantisi vermiyor. Öneri: veri işini ve verisini ayrı bir kamuya açık depoya taşımak (GitHub Pages ile yayın). Adres uygulamanın içine gömüldüğü için yayından ÖNCE karar verilmeli; uygulama birkaç adresi sırayla deneyebilir.
3. **(Şimdilik bırakıldı, aynı gerekçe.) Tetikleyici.** GitHub'ın zamanlayıcısına ek olarak dış bir zamanlayıcı (Cloudflare Workers ya da cron-job.org) işi `workflow_dispatch` ile başlatır; erişim anahtarı yalnız veri deposunun iş akışına yetkili olmalı (aynı depodaki TestFlight iş akışını başlatabilmemeli, bu yüzden ayrı depo). Alternatifler: kendi kendini zincirleyen iş, bilgisayarda Görev Zamanlayıcı.
## 5. Aşama durumu

Güncel durum `PROJECT_STATUS.md` içinde. Açık işler (Open-Meteo 2026-12-02'de olumlu yanıt verdi; ücretsiz limit aşılırsa ücretli plan alınır, anahtar ikili dosyaya konmaz, vekil gerekir); ekranın cihazda denenmesi; ICON/GEM ve ortak değerlendirme (iki model karşılaştırması 2026-12-02'de yapıldı).
