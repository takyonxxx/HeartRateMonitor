//
//  Localization.swift
//  HeartRateMonitor
//
//  TR/EN dil destegi. Ceviriler gomulu tabloda tutulur; .lproj veya proje
//  yerellestirme ayari gerektirmez. Dil, uygulama icinden anlik degistirilebilir.
//

import SwiftUI
import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, turkish, english
    var id: String { rawValue }
}

final class LocalizationManager: ObservableObject {
    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "app_language") }
    }

    init() {
        let raw = UserDefaults.standard.string(forKey: "app_language") ?? AppLanguage.system.rawValue
        language = AppLanguage(rawValue: raw) ?? .system
    }

    /// Aktif dil kodu: "tr" veya "en"
    var code: String {
        switch language {
        case .turkish: return "tr"
        case .english: return "en"
        case .system:
            let pref = Locale.preferredLanguages.first ?? "en"
            return pref.hasPrefix("tr") ? "tr" : "en"
        }
    }

    var localeIdentifier: String { code }

    /// Anahtardan yerellestirilmis metin
    func t(_ key: String) -> String {
        let entry = Self.strings[key]
        return entry?[code] ?? entry?["en"] ?? key
    }

    /// Dile gore yuzde bicimi (TR: %85, EN: 85%)
    func percent(_ value: Int) -> String {
        code == "tr" ? "%\(value)" : "\(value)%"
    }

    // MARK: - Ceviri tablosu (key -> [lang: text])
    static let strings: [String: [String: String]] = [
        "app.title":        ["tr": "Nabız Ölçer",                 "en": "Heart Rate Monitor"],
        "app.subtitle":     ["tr": "PPG Tabanlı Kalp Atış Hızı",  "en": "PPG-Based Heart Rate"],

        "measure.place":    ["tr": "Parmağınızı arka kameraya ve flaşa yerleştirin",
                             "en": "Place your finger on the rear camera and flash"],
        "measure.hint":     ["tr": "Hafifçe bastırın ve ölçüm boyunca sabit tutun",
                             "en": "Press gently and hold still during the measurement"],
        "measure.start":    ["tr": "Ölçümü Başlat",               "en": "Start Measurement"],
        "measure.stop":     ["tr": "Durdur",                      "en": "Stop"],

        "signal.label":     ["tr": "Sinyal",                      "en": "Signal"],
        "quality.poor":     ["tr": "Zayıf",                       "en": "Poor"],
        "quality.fair":     ["tr": "Orta",                        "en": "Fair"],
        "quality.good":     ["tr": "İyi",                         "en": "Good"],
        "quality.excellent":["tr": "Mükemmel",                    "en": "Excellent"],

        "result.title":     ["tr": "Sonuç",                       "en": "Result"],
        "result.confidence":["tr": "Güven",                       "en": "Confidence"],
        "unit.bpm":         ["tr": "BPM",                         "en": "BPM"],
        "unit.ms":          ["tr": "ms",                          "en": "ms"],
        "unit.permin":      ["tr": "/dk",                         "en": "/min"],

        "metric.hrv":       ["tr": "HRV (RMSSD)",                 "en": "HRV (RMSSD)"],
        "metric.resp":      ["tr": "Solunum",                     "en": "Respiration"],
        "metric.perfusion": ["tr": "Perfüzyon",                   "en": "Perfusion"],
        "metric.quality":   ["tr": "Sinyal Kalitesi",             "en": "Signal Quality"],

        "note.lowconf":     ["tr": "Güven düşük. Parmağınızı sabit tutup flaşı tam kapatarak tekrar deneyin.",
                             "en": "Low confidence. Keep your finger still, fully cover the flash, and try again."],
        "note.failed":      ["tr": "Nabız alınamadı. Parmağınızı arka kameraya ve flaşa hafifçe bastırıp sabit tutarak tekrar deneyin.",
                             "en": "Couldn't read your pulse. Gently press your finger on the rear camera and flash, hold still, and try again."],
        "note.disclaimer":  ["tr": "Bu bir tıbbi cihaz değildir. Sonuçlar bilgilendirme amaçlıdır; tıbbi kararlar için onaylı cihaz ve doktora başvurun.",
                             "en": "This is not a medical device. Results are informational only; consult approved devices and a doctor for medical decisions."],

        "history.title":    ["tr": "Geçmiş Ölçümler",             "en": "Past Measurements"],
        "history.clear":    ["tr": "Temizle",                     "en": "Clear"],
        "history.empty":    ["tr": "Henüz ölçüm yok",             "en": "No measurements yet"],
        "history.hrv":      ["tr": "HRV",                         "en": "HRV"],
        "history.resp":     ["tr": "Sol.",                        "en": "Resp."],

        "camera.title":     ["tr": "Kamera Seçimi",               "en": "Camera Selection"],
        "camera.desc":      ["tr": "Nabız ölçümü için flaşa en yakın kamerayı (Ana Kamera) kullanmanız önerilir. Seçiminiz kaydedilir.",
                             "en": "For heart-rate measurement, use the camera closest to the flash (Main Camera). Your choice is saved."],
        "camera.recommended":["tr": "Önerilen - En iyi sonuç",    "en": "Recommended - Best result"],
        "camera.ok":        ["tr": "Tamam",                       "en": "OK"],
        "camera.main":      ["tr": "Ana Kamera (Önerilen)",       "en": "Main Camera (Recommended)"],
        "camera.tele":      ["tr": "Telefoto Kamera",             "en": "Telephoto Camera"],
        "camera.ultrawide": ["tr": "Ultra Geniş Açı",             "en": "Ultra Wide"],
        "camera.generic":   ["tr": "Kamera",                      "en": "Camera"],

        "lang.title":       ["tr": "Dil",                         "en": "Language"],
        "lang.turkish":     ["tr": "Türkçe",                      "en": "Turkish"],
        "lang.english":     ["tr": "İngilizce",                   "en": "English"],
        "lang.system":      ["tr": "Sistem",                      "en": "System"]
    ]
}
