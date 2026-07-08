# Nabız Ölçer / Heart Rate Monitor

iPhone kamerası ve flaşı ile parmaktan PPG (Photoplethysmography) sinyali yakalayıp **nabız (kalp atış hızı)** ölçen iOS uygulaması. TR/EN dil desteği içerir.

## ⚠️ Önemli Uyarı

**Bu uygulama bir tıbbi cihaz değildir. Sonuçlar yalnızca bilgilendirme amaçlıdır. Tıbbi kararlar için onaylı cihazlar kullanın ve doktorunuza danışın.**

## Özellikler

- iPhone kamera + flaş ile PPG sinyal yakalama
- Nabız (BPM) — otokorelasyon + alt-pencere medyanı ile gürültüye dayanıklı tahmin
- Destekleyici metrikler: HRV (RMSSD), solunum hızı, perfüzyon indeksi
- Güven skoru; tutarsız/gürültülü ölçümler otomatik reddedilir
- Türkçe / İngilizce (uygulama içi anlık dil değişimi + cihaz dili desteği)
- Ölçüm geçmişi

## Nasıl Çalışır

Parmak arka kameraya ve flaşa hafifçe bastırılır. Flaş sabit ışık kaynağı olur; her karede merkez bölgeden kırmızı kanal ortalaması alınır.

1. Örnekleme: her kare gerçek zaman damgasıyla toplanır, tekdüze ızgaraya interpole edilir.
2. Filtreleme: 0.7-3.5 Hz bant geçirgen ile nabız bandı izole edilir.
3. Nabız: sinyal 6 sn'lik kayan alt pencerelere bölünür; her pencerede otokorelasyonla HR bulunur, medyan alınır. Pencereler uyuşmuyorsa ölçüm reddedilir. Oktav (2x hız) hatasına karşı düzeltme uygulanır.
4. HRV / solunum / perfüzyon: tepe aralıkları, baseline modülasyonu ve AC/DC oranından hesaplanır.

## Sistem Gereksinimleri

- iOS 17.0+
- Flaşlı iPhone (arka kamera)
- Xcode 15+

## Proje Yapısı

- HeartRateMonitorApp.swift - uygulama giris noktasi
- Localization.swift - TR/EN dil yoneticisi ve ceviri tablosu
- Views/ContentView.swift - arayuz
- ViewModels/HeartRateViewModel.swift - HeartRateViewModel
- Services/CameraService.swift - kamera + PPG yakalama
- Services/PPGSignalProcessor.swift - sinyal isleme (HR/HRV/solunum/perfuzyon)
- en.lproj / tr.lproj - uygulama adi yerellestirmesi
- Info.plist

Not: proje/hedef adi tarihsel olarak HeartRateMonitor olarak kalmistir; uygulama artik yalnizca nabiz olcer.
