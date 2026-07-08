//
//  HeartRateViewModel.swift
//  HeartRateMonitor
//
//  Nabiz olcumu ViewModel'i - PPG tabanli kalp atis hizi ve destekleyici metrikler.
//

import SwiftUI
import Combine

@MainActor
class HeartRateViewModel: ObservableObject {
    // MARK: - Published Properties
    @Published var isMeasuring = false
    @Published var measurementComplete = false
    @Published var progress: Double = 0
    @Published var ppgSamples: [Double] = []
    @Published var signalQuality: SignalQuality = .poor

    // Sonuc
    @Published var vitals: Vitals = .invalid

    // Gecmis
    @Published var measurementHistory: [HeartRateMeasurement] = []

    // MARK: - Private Properties
    var cameraService: CameraService?
    private var signalProcessor: PPGSignalProcessor?
    private var cancellables = Set<AnyCancellable>()
    private var rawSamples: [RawPPGSample] = []
    private var measurementTimer: Timer?
    private let measurementDuration: TimeInterval = 20 // 20 saniye olcum

    // MARK: - Initialization
    init() {
        setupServices()
        loadHistory()
    }

    private func setupServices() {
        cameraService = CameraService()
        signalProcessor = PPGSignalProcessor()

        // Canli dalga formu (gorsel)
        cameraService?.ppgValuePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.processPPGSample(value)
            }
            .store(in: &cancellables)

        // Sinyal kalitesi
        cameraService?.signalQualityPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] quality in
                self?.signalQuality = quality
            }
            .store(in: &cancellables)

        // Zaman damgali ham ornekler (analiz)
        cameraService?.rawSamplePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sample in
                self?.rawSamples.append(sample)
            }
            .store(in: &cancellables)
    }

    // MARK: - Public Methods
    func startMeasurement() {
        guard !isMeasuring else { return }

        isMeasuring = true
        measurementComplete = false
        progress = 0
        ppgSamples = []
        rawSamples.removeAll()
        vitals = .invalid

        cameraService?.startCapture()

        var elapsed: TimeInterval = 0
        measurementTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self = self else { timer.invalidate(); return }
                elapsed += 0.1
                self.progress = min(elapsed / self.measurementDuration, 1.0)
                if elapsed >= self.measurementDuration {
                    timer.invalidate()
                    self.finishMeasurement()
                }
            }
        }
    }

    func stopMeasurement() {
        measurementTimer?.invalidate()
        measurementTimer = nil
        cameraService?.stopCapture()
        isMeasuring = false

        // Yeterli veri varsa analiz yap
        if rawSamples.count > 100 {
            finishMeasurement()
        }
    }

    func clearHistory() {
        measurementHistory.removeAll()
        saveHistory()
    }

    // MARK: - Private Methods
    private func processPPGSample(_ value: Double) {
        ppgSamples.append(value)
        if ppgSamples.count > 200 { ppgSamples.removeFirst() }
    }

    private func finishMeasurement() {
        isMeasuring = false
        cameraService?.stopCapture()

        guard let processor = signalProcessor else { return }

        let v = processor.analyze(samples: rawSamples)
        vitals = v
        measurementComplete = true

        print("Nabiz olcumu tamamlandi: HR=\(Int(v.heartRate)) bpm, "
              + "HRV(RMSSD)=\(Int(v.hrvRMSSD)) ms, Solunum=\(Int(v.respirationRate))/dk, "
              + "PI=\(String(format: "%.1f", v.perfusionIndex))%, Guven=\(String(format: "%.2f", v.confidence))")

        // Gecerli olcumu gecmise ekle
        if v.isValid {
            let measurement = HeartRateMeasurement(
                id: UUID(),
                date: Date(),
                heartRate: v.heartRate,
                hrvRMSSD: v.hrvRMSSD,
                respirationRate: v.respirationRate,
                confidence: v.confidence
            )
            measurementHistory.insert(measurement, at: 0)
            saveHistory()
        }
    }

    // MARK: - Persistence
    private func saveHistory() {
        if let encoded = try? JSONEncoder().encode(measurementHistory) {
            UserDefaults.standard.set(encoded, forKey: "heartRateHistory")
        }
    }

    private func loadHistory() {
        if let data = UserDefaults.standard.data(forKey: "heartRateHistory"),
           let decoded = try? JSONDecoder().decode([HeartRateMeasurement].self, from: data) {
            measurementHistory = decoded
        }
    }
}

// MARK: - Supporting Types
enum SignalQuality {
    case poor, fair, good, excellent

    /// Yerellestirme anahtari (view'da LocalizationManager.t ile cozulur)
    var key: String {
        switch self {
        case .poor: return "quality.poor"
        case .fair: return "quality.fair"
        case .good: return "quality.good"
        case .excellent: return "quality.excellent"
        }
    }

    var color: Color {
        switch self {
        case .poor: return .red
        case .fair: return .orange
        case .good: return .yellow
        case .excellent: return .green
        }
    }

    var icon: String {
        switch self {
        case .poor: return "wifi.exclamationmark"
        default: return "wifi"
        }
    }

    var bars: Int {
        switch self {
        case .poor: return 1
        case .fair: return 2
        case .good: return 3
        case .excellent: return 4
        }
    }
}

struct HeartRateMeasurement: Identifiable, Codable {
    let id: UUID
    let date: Date
    let heartRate: Double
    let hrvRMSSD: Double
    let respirationRate: Double
    let confidence: Double
}
