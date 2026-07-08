//
//  ContentView.swift
//  HeartRateMonitor
//
//  Ana kullanici arayuzu - PPG tabanli nabiz olcer (TR/EN)
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var loc: LocalizationManager
    @StateObject private var viewModel = HeartRateViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "1a1a2e"), Color(hex: "16213e")],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 24) {
                    HeaderView(viewModel: viewModel)

                    ScrollView {
                        VStack(spacing: 20) {
                            MeasurementCardView(viewModel: viewModel)

                            if viewModel.measurementComplete {
                                ResultsView(viewModel: viewModel)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .opacity
                                    ))
                            }

                            HistoryView(viewModel: viewModel)
                        }
                        .padding(.horizontal)
                    }

                    Spacer()
                }
            }
            .navigationBarHidden(true)
        }
    }
}

// MARK: - Header View
struct HeaderView: View {
    @EnvironmentObject var loc: LocalizationManager
    @ObservedObject var viewModel: HeartRateViewModel
    @State private var showCameraSelection = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(loc.t("app.title"))
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)

                Text(loc.t("app.subtitle"))
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }

            Spacer()

            // Dil secici
            Menu {
                Picker(loc.t("lang.title"), selection: $loc.language) {
                    Text(loc.t("lang.turkish")).tag(AppLanguage.turkish)
                    Text(loc.t("lang.english")).tag(AppLanguage.english)
                    Text(loc.t("lang.system")).tag(AppLanguage.system)
                }
            } label: {
                Image(systemName: "globe")
                    .font(.system(size: 26))
                    .foregroundColor(.white.opacity(0.85))
            }
            .padding(.trailing, 6)

            Button(action: { showCameraSelection = true }) {
                Image(systemName: "camera.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(
                        LinearGradient(colors: [.pink, .red],
                                       startPoint: .leading, endPoint: .trailing)
                    )
            }
            .sheet(isPresented: $showCameraSelection) {
                CameraSelectionSheet(viewModel: viewModel)
                    .environmentObject(loc)
            }
        }
        .padding(.horizontal)
        .padding(.top, 20)
    }
}

// MARK: - Measurement Card View
struct MeasurementCardView: View {
    @EnvironmentObject var loc: LocalizationManager
    @ObservedObject var viewModel: HeartRateViewModel

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color.black.opacity(0.3))
                    .frame(height: 200)

                if viewModel.isMeasuring {
                    VStack(spacing: 0) {
                        HStack {
                            CameraPreviewView(cameraService: viewModel.cameraService)
                                .frame(width: 120, height: 90)
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(Color.pink.opacity(0.5), lineWidth: 2)
                                )
                                .padding(.leading, 12)
                                .padding(.top, 8)
                            Spacer()
                        }
                        Spacer()
                        PPGWaveformView(samples: viewModel.ppgSamples)
                            .frame(height: 80)
                            .padding(.horizontal)
                            .padding(.bottom, 30)
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 48))
                            .foregroundColor(.pink)

                        Text(loc.t("measure.place"))
                            .font(.callout)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)

                        Text(loc.t("measure.hint"))
                            .font(.caption2)
                            .foregroundColor(.gray.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal)
                }

                if viewModel.isMeasuring {
                    VStack {
                        Spacer()
                        ProgressView(value: viewModel.progress)
                            .progressViewStyle(LinearProgressViewStyle(tint: .pink))
                            .padding(.horizontal)
                            .padding(.bottom, 8)
                        Text("\(Int(viewModel.progress * 100))%")
                            .font(.caption)
                            .foregroundColor(.pink)
                            .padding(.bottom, 12)
                    }
                }
            }

            Button(action: {
                if viewModel.isMeasuring {
                    viewModel.stopMeasurement()
                } else {
                    viewModel.startMeasurement()
                }
            }) {
                HStack {
                    Image(systemName: viewModel.isMeasuring ? "stop.fill" : "heart.fill")
                    Text(viewModel.isMeasuring ? loc.t("measure.stop") : loc.t("measure.start"))
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    LinearGradient(
                        colors: viewModel.isMeasuring ? [.red, .orange] : [.pink, .red],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .foregroundColor(.white)
                .cornerRadius(16)
            }

            if viewModel.isMeasuring {
                SignalQualityIndicator(quality: viewModel.signalQuality)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 24).fill(Color.white.opacity(0.05)))
    }
}

// MARK: - PPG Waveform View
struct PPGWaveformView: View {
    let samples: [Double]

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                guard samples.count > 1 else { return }
                let width = geometry.size.width
                let height = geometry.size.height
                let stepX = width / CGFloat(samples.count - 1)
                let minVal = samples.min() ?? 0
                let maxVal = samples.max() ?? 1
                let range = max(maxVal - minVal, 0.001)

                for (index, sample) in samples.enumerated() {
                    let x = CGFloat(index) * stepX
                    let normalizedY = (sample - minVal) / range
                    let y = height - (normalizedY * height * 0.8) - height * 0.1
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(
                LinearGradient(colors: [.pink, .red],
                               startPoint: .leading, endPoint: .trailing),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )
        }
    }
}

// MARK: - Signal Quality Indicator
struct SignalQualityIndicator: View {
    @EnvironmentObject var loc: LocalizationManager
    let quality: SignalQuality

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: quality.icon).foregroundColor(quality.color)
            Text("\(loc.t("signal.label")): \(loc.t(quality.key))")
                .font(.caption).foregroundColor(quality.color)
            Spacer()
            HStack(spacing: 2) {
                ForEach(0..<4) { index in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(index < quality.bars ? quality.color : Color.gray.opacity(0.3))
                        .frame(width: 4, height: CGFloat(8 + index * 4))
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.black.opacity(0.2))
        .cornerRadius(12)
    }
}

// MARK: - Results View
struct ResultsView: View {
    @EnvironmentObject var loc: LocalizationManager
    @ObservedObject var viewModel: HeartRateViewModel

    var body: some View {
        VStack(spacing: 16) {
            Text(loc.t("result.title"))
                .font(.headline).foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            if viewModel.vitals.isValid {
                // Nabiz (ana sonuc)
                VStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.pink)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Int(viewModel.vitals.heartRate.rounded()))")
                            .font(.system(size: 56, weight: .bold))
                            .foregroundColor(.white)
                        Text(loc.t("unit.bpm"))
                            .font(.title3).foregroundColor(.gray)
                    }
                    Text("\(loc.t("result.confidence")): \(loc.percent(Int(viewModel.vitals.confidence * 100)))")
                        .font(.caption)
                        .foregroundColor(confidenceColor)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(Color.white.opacity(0.05))
                .cornerRadius(16)

                // Destekleyici metrikler
                HStack(spacing: 12) {
                    MetricCell(title: loc.t("metric.hrv"),
                               value: "\(Int(viewModel.vitals.hrvRMSSD.rounded()))",
                               unit: loc.t("unit.ms"), icon: "waveform.path.ecg")
                    MetricCell(title: loc.t("metric.resp"),
                               value: viewModel.vitals.respirationRate > 0 ? "\(Int(viewModel.vitals.respirationRate.rounded()))" : "--",
                               unit: loc.t("unit.permin"), icon: "lungs.fill")
                }
                HStack(spacing: 12) {
                    MetricCell(title: loc.t("metric.perfusion"),
                               value: String(format: "%.1f", viewModel.vitals.perfusionIndex),
                               unit: "%", icon: "drop.fill")
                    MetricCell(title: loc.t("metric.quality"),
                               value: loc.percent(Int(viewModel.vitals.signalQuality * 100)),
                               unit: "", icon: "antenna.radiowaves.left.and.right")
                }

                if viewModel.vitals.confidence < 0.5 {
                    InfoNote(text: loc.t("note.lowconf"), color: .orange, icon: "exclamationmark.triangle.fill")
                }
            } else {
                InfoNote(text: loc.t("note.failed"), color: .orange, icon: "exclamationmark.triangle.fill")
            }

            InfoNote(text: loc.t("note.disclaimer"), color: .gray, icon: "info.circle.fill")
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 24).fill(Color.white.opacity(0.05)))
    }

    private var confidenceColor: Color {
        let c = viewModel.vitals.confidence
        if c >= 0.7 { return .green }
        if c >= 0.4 { return .yellow }
        return .orange
    }
}

// MARK: - Metric Cell
struct MetricCell: View {
    let title: String
    let value: String
    let unit: String
    let icon: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.callout).foregroundColor(.pink)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title3.bold()).foregroundColor(.white)
                if !unit.isEmpty {
                    Text(unit).font(.caption2).foregroundColor(.gray)
                }
            }
            Text(title).font(.caption2).foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.2))
        .cornerRadius(12)
    }
}

// MARK: - Info Note
struct InfoNote: View {
    let text: String
    let color: Color
    let icon: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundColor(color)
            Text(text).font(.caption).foregroundColor(.gray)
        }
        .padding()
        .background(color.opacity(0.1))
        .cornerRadius(12)
    }
}

// MARK: - History View
struct HistoryView: View {
    @EnvironmentObject var loc: LocalizationManager
    @ObservedObject var viewModel: HeartRateViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(loc.t("history.title"))
                    .font(.headline).foregroundColor(.white)
                Spacer()
                if !viewModel.measurementHistory.isEmpty {
                    Button(loc.t("history.clear")) { viewModel.clearHistory() }
                        .font(.caption).foregroundColor(.red)
                }
            }

            if viewModel.measurementHistory.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.title).foregroundColor(.gray)
                        Text(loc.t("history.empty")).font(.caption).foregroundColor(.gray)
                    }
                    .padding(.vertical, 20)
                    Spacer()
                }
            } else {
                ForEach(viewModel.measurementHistory.prefix(8)) { measurement in
                    HistoryItemView(measurement: measurement)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 24).fill(Color.white.opacity(0.05)))
    }
}

// MARK: - History Item View
struct HistoryItemView: View {
    @EnvironmentObject var loc: LocalizationManager
    let measurement: HeartRateMeasurement

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(measurement.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundColor(.gray)
                Text("\(loc.t("history.hrv")) \(Int(measurement.hrvRMSSD)) \(loc.t("unit.ms"))  •  \(loc.t("history.resp")) \(Int(measurement.respirationRate))\(loc.t("unit.permin"))")
                    .font(.caption2).foregroundColor(.gray.opacity(0.8))
            }
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill").font(.caption).foregroundColor(.pink)
                Text("\(Int(measurement.heartRate.rounded()))")
                    .font(.title3.bold()).foregroundColor(.white)
                Text(loc.t("unit.bpm")).font(.caption2).foregroundColor(.gray)
            }
        }
        .padding()
        .background(Color.black.opacity(0.2))
        .cornerRadius(12)
    }
}

// MARK: - Camera Preview View
struct CameraPreviewView: UIViewRepresentable {
    let cameraService: CameraService?

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .black
        if let previewLayer = cameraService?.previewLayer {
            DispatchQueue.main.async {
                previewLayer.frame = view.bounds
                view.layer.addSublayer(previewLayer)
            }
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if let previewLayer = cameraService?.previewLayer {
            DispatchQueue.main.async { previewLayer.frame = uiView.bounds }
        }
    }
}

// MARK: - Camera Selection Sheet
struct CameraSelectionSheet: View {
    @EnvironmentObject var loc: LocalizationManager
    @ObservedObject var viewModel: HeartRateViewModel
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(hex: "1a1a2e"), Color(hex: "16213e")],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        Image(systemName: "camera.metering.multispot")
                            .font(.system(size: 60))
                            .foregroundStyle(
                                LinearGradient(colors: [.pink, .red],
                                               startPoint: .leading, endPoint: .trailing)
                            )
                        Text(loc.t("camera.title")).font(.title.bold()).foregroundColor(.white)
                        Text(loc.t("camera.desc"))
                            .font(.callout).foregroundColor(.gray)
                            .multilineTextAlignment(.center).padding(.horizontal)
                    }
                    .padding(.top, 40)

                    VStack(spacing: 12) {
                        ForEach(viewModel.cameraService?.availableCameras ?? []) { camera in
                            Button(action: {
                                viewModel.cameraService?.switchCamera(to: camera.id)
                            }) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(loc.t(camera.name)).font(.headline).foregroundColor(.white)
                                        if camera.isRecommended {
                                            Text(loc.t("camera.recommended"))
                                                .font(.caption).foregroundColor(.green)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: viewModel.cameraService?.selectedCameraID == camera.id ? "checkmark.circle.fill" : "circle")
                                        .font(.title2)
                                        .foregroundColor(viewModel.cameraService?.selectedCameraID == camera.id ? .pink : .gray)
                                }
                                .padding()
                                .background(
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(viewModel.cameraService?.selectedCameraID == camera.id ? Color.pink.opacity(0.2) : Color.white.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(camera.isRecommended ? Color.green.opacity(0.5) : Color.clear, lineWidth: 2)
                                )
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(.horizontal)

                    Spacer()

                    Button(action: { dismiss() }) {
                        Text(loc.t("camera.ok"))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(LinearGradient(colors: [.pink, .red],
                                                       startPoint: .leading, endPoint: .trailing))
                            .foregroundColor(.white)
                            .cornerRadius(16)
                    }
                    .padding(.horizontal).padding(.bottom, 20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                    }
                }
            }
        }
    }
}

// MARK: - Color Extension
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(.sRGB,
                  red: Double(r) / 255, green: Double(g) / 255,
                  blue: Double(b) / 255, opacity: Double(a) / 255)
    }
}

#Preview {
    ContentView()
        .environmentObject(LocalizationManager())
}
