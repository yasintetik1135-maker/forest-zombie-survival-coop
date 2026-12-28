# Forest Survival Co-op (3D Mobile FPS)

Godot 4.3 (Mobile Renderer) ile geliştirilen, Android APK olarak derlenen, LAN Co-op (Host-as-Server) destekli, The Forest tarzı 3D kitap/blueprint inşa ve 3D örtü envanter sistemine sahip 1. şahıs orman zombi hayatta kalma oyunu.

## Teknik Mimari
- **Motor:** Godot 4.3 (`Mobile` renderer, ETC2/ASTC VRAM sıkıştırma, ARM64 Android 10+ / API 29+).
- **Ölçek ve Eksen:** `1 birim = 1 metre`, Y-yukarı, `-Z` ileri.
- **FPS Viewmodel (Anti-Clipping):** Ana dünya kamerası (`cull_mask = 1`) üzerine şeffaf `SubViewport` viewmodel kamerası (`cull_mask = 2`) bindirilir; FPS eller, balta ve el feneri duvarların/uçağın içine asla girmez.
- **3D Model Pipeline:** Tüm `.glb` modeller `assets/models/` klasöründe yerel paketlenir ve `tools/generate_models.py` ile yeniden üretilebilir. Herhangi bir `.glb` dosyasını aynı dosya adı ve ölçekle (`1 birim = 1m`, `-Z` ileri) değiştirmeniz yeterlidir.
- **CI/CD:** `.github/workflows/build-apk.yml` her `main` push'unda veya manuel tetiklemede `ForestSurvival-debug.apk` artifact'ı üretir.

## Fazlar
- [x] **Faz 1:** Proje iskeleti, GitHub Actions APK pipeline, 5 POI bölgeli orman haritası, içi gezilebilir 3D uçak enkazı, dinamik gece-gündüz/sis/yağmur, anti-clipping FPS eller/balta/fener ve mobil kontroller.
- [ ] **Faz 2:** LAN Co-op (Host-as-Server, UDP oda keşfi + IP girişi), 4 sınıflı lobi, 3. şahıs senkronize karakterler.
- [ ] **Faz 3:** İki yandan tutulan animasyonlu 3D Hayatta Kalma Kitabı, Co-op hayalet taslak inşa ve 3D örtü envanter + canlı üretim.
- [ ] **Faz 4:** 3 slotlu senkronize JSON kayıt sistemi (`player_id` bazlı).
- [ ] **Faz 5:** 3D yolcu uçağı kabininde senkronize sinematik intro.
- [ ] **Faz 6:** 4 zombi türü, gizlilik/ses, silahlar, hayatta kalma barları, Revive, ortak sandık ve 3D ping.
- [ ] **Faz 7:** Kurtarma görevi (akü/jeneratör/telsiz/helikopter) ve final APK optimizasyonu.
