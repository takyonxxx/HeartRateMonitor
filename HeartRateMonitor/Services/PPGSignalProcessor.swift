//
//  PPGSignalProcessor.swift
//  HeartRateMonitor
//
//  PPG sinyal isleme: nabiz (HR), HRV, solunum ve perfuzyon.
//  Fiziksel olarak dogrulanabilir yontemler; tibbi cihaz degildir.
//

import Foundation

/// Kameradan gelen ham kare ornegi. Her ornek gercek zaman damgasi tasir.
struct RawPPGSample {
    let red: Double     // Merkez ROI ortalama kirmizi kanal (0-255)
    let green: Double   // Merkez ROI ortalama yesil kanal (0-255)
    let t: Double       // Saniye cinsinden zaman damgasi (presentation timestamp)
}

/// PPG'den guvenilir sekilde cikarilabilen hayati bulgular.
struct Vitals {
    let heartRate: Double        // BPM
    let hrvRMSSD: Double         // ms
    let hrvSDNN: Double          // ms
    let respirationRate: Double  // solunum/dakika
    let perfusionIndex: Double   // % (AC_pp / DC)
    let signalQuality: Double    // 0..1
    let confidence: Double       // 0..1
    let ibis: [Double]           // atimlar arasi araliklar (ms)
    let sampleRate: Double       // etkin ornekleme hizi (Hz)

    var isValid: Bool { heartRate >= 40 && heartRate <= 200 && confidence >= 0.35 }

    static let invalid = Vitals(heartRate: 0, hrvRMSSD: 0, hrvSDNN: 0,
                                respirationRate: 0, perfusionIndex: 0,
                                signalQuality: 0, confidence: 0,
                                ibis: [], sampleRate: 0)
}

class PPGSignalProcessor {

    // Nabiz bandi (Hz) ~ 42..210 BPM
    private let hrLowHz = 0.7
    private let hrHighHz = 3.5
    // Solunum bandi (Hz) ~ 6..30 solunum/dk
    private let respLowHz = 0.1
    private let respHighHz = 0.5

    // MARK: - Ana giris: ham ornek dizisinden Vitals uret
    func analyze(samples raw: [RawPPGSample]) -> Vitals {
        // Baslangictaki oturma/parlaklik oturma suresini at (ilk 2 sn)
        let trimmed = dropSettling(raw, seconds: 2.0)
        guard trimmed.count >= 32 else { return .invalid }

        // 1) Etkin ornekleme hizini gercek zaman damgalarindan hesapla
        let duration = trimmed.last!.t - trimmed.first!.t
        guard duration > 3.0 else { return .invalid }
        let fs = Double(trimmed.count - 1) / duration

        // 2) Ham kirmizi kanali tekduze izgaraya interpole et (kare dususlerini duzeltir)
        let targetFs = 30.0
        let redUniform = resampleUniform(trimmed.map { ($0.t, $0.red) }, targetFs: targetFs)
        guard redUniform.count >= 32 else { return .invalid }

        let dc = mean(redUniform)                          // ham DC (perfuzyon icin)
        let pulse = bandpass(redUniform, lowHz: hrLowHz, highHz: hrHighHz, fs: targetFs)

        // 3) NABIZ: alt-pencere medyani + harmonik duzeltme.
        //    Pencereler birbirini tutmuyorsa (gurultulu/oturmamis sinyal) olcum reddedilir.
        let hrEst = heartRateRobust(pulse, fs: targetFs)
        guard hrEst.agreement >= 0.5, hrEst.bpm >= 40, hrEst.bpm <= 200 else {
            return .invalid
        }
        let hr = hrEst.bpm
        let acStrength = hrEst.strength

        // 4) HRV: tepe tespiti + IBI + outlier reddi
        let peaks = detectPeaks(pulse, fs: targetFs, expectedBPM: hr)
        let ibis = interbeatIntervals(peaks: peaks, fs: targetFs)
        let (rmssd, sdnn) = hrvMetrics(ibis)

        // 5) SOLUNUM: baseline modulasyonu (0.1-0.5 Hz)
        let respRate = respirationRate(redUniform, fs: targetFs)

        // 6) PERFUZYON: gercek AC_pp / DC
        let acPP = percentile(pulse, 0.98) - percentile(pulse, 0.02)
        let perfusion = (acPP / max(dc, 1.0)) * 100.0

        // 7) Kalite ve guven (alt-pencere uyumu dahil)
        let snr = signalToNoise(pulse: pulse)
        let quality = signalQualityScore(dc: dc, perfusion: perfusion, snr: snr, acStrength: acStrength)
        let stability = ibiStabilityScore(ibis)
        let confidence = clamp(0.25 * quality + 0.25 * min(acStrength, 1.0)
                               + 0.20 * stability + 0.30 * hrEst.agreement, 0, 1)

        return Vitals(heartRate: hr, hrvRMSSD: rmssd, hrvSDNN: sdnn,
                      respirationRate: respRate, perfusionIndex: perfusion,
                      signalQuality: quality, confidence: confidence,
                      ibis: ibis, sampleRate: fs)
    }

    // MARK: - Zaman/ornekleme yardimcilari
    private func dropSettling(_ s: [RawPPGSample], seconds: Double) -> [RawPPGSample] {
        guard let t0 = s.first?.t else { return s }
        return s.filter { $0.t - t0 >= seconds }
    }

    /// Duzensiz zamanli (t, value) ciftlerini tekduze targetFs izgaraya lineer interpole eder.
    private func resampleUniform(_ pairs: [(Double, Double)], targetFs: Double) -> [Double] {
        guard let first = pairs.first, let last = pairs.last, pairs.count >= 2 else { return [] }
        let dt = 1.0 / targetFs
        let n = Int((last.0 - first.0) / dt)
        guard n > 0 else { return [] }

        var out = [Double](repeating: 0, count: n)
        var j = 0
        for i in 0..<n {
            let t = first.0 + Double(i) * dt
            while j < pairs.count - 2 && pairs[j + 1].0 < t { j += 1 }
            let (t0, v0) = pairs[j]
            let (t1, v1) = pairs[min(j + 1, pairs.count - 1)]
            let span = t1 - t0
            let a = span > 1e-6 ? (t - t0) / span : 0
            out[i] = v0 + (v1 - v0) * clamp(a, 0, 1)
        }
        return out
    }

    // MARK: - Filtreleme
    /// Detrend (hareketli ortalama cikarma) + low-pass => bant gecirgen.
    private func bandpass(_ x: [Double], lowHz: Double, highHz: Double, fs: Double) -> [Double] {
        guard x.count > 8 else { return x }
        let trendWin = max(3, Int(fs / max(lowHz, 0.01)))
        let trend = movingAverage(x, windowSize: trendWin)
        var hp = [Double](repeating: 0, count: x.count)
        for i in 0..<x.count { hp[i] = x[i] - trend[i] }
        let lpWin = max(2, Int(fs / max(highHz, 0.01)))
        return movingAverage(hp, windowSize: lpWin)
    }

    private func movingAverage(_ signal: [Double], windowSize: Int) -> [Double] {
        guard signal.count >= windowSize, windowSize > 1 else { return signal }
        var result = [Double](repeating: 0, count: signal.count)
        let half = windowSize / 2
        for i in 0..<signal.count {
            let start = max(0, i - half)
            let end = min(signal.count - 1, i + half)
            var s = 0.0
            for k in start...end { s += signal[k] }
            result[i] = s / Double(end - start + 1)
        }
        return result
    }

    // MARK: - Nabiz (otokorelasyon, tek pencere)
    private func heartRateByAutocorrelation(_ x: [Double], fs: Double) -> (bpm: Double, strength: Double) {
        let n = x.count
        guard n > 16 else { return (0, 0) }
        let m = mean(x)
        let centered = x.map { $0 - m }
        let energy = centered.reduce(0) { $0 + $1 * $1 }
        guard energy > 1e-9 else { return (0, 0) }

        let minLag = Int(fs / hrHighHz)
        let maxLag = Int(fs / hrLowHz)
        guard maxLag < n, minLag >= 1, minLag < maxLag else { return (0, 0) }

        func ac(_ lag: Int) -> Double {
            guard lag > 0, lag < n else { return 0 }
            var acc = 0.0
            for i in 0..<(n - lag) { acc += centered[i] * centered[i + lag] }
            return acc / energy
        }

        var bestLag = -1
        var bestVal = -Double.greatestFiniteMagnitude
        for lag in minLag...maxLag {
            let norm = ac(lag)
            if norm > bestVal { bestVal = norm; bestLag = lag }
        }
        guard bestLag > 0 else { return (0, 0) }

        // Oktav (2x hiz) hatasi koruma: 2*lag'de de guclu korelasyon varsa
        // temel periyot oradadir -> gercek hiz yaridir (144 -> 72 gibi).
        var chosenLag = bestLag
        var chosenVal = bestVal
        let doubleLag = bestLag * 2
        if doubleLag <= maxLag {
            let dv = ac(doubleLag)
            if dv >= 0.8 * bestVal { chosenLag = doubleLag; chosenVal = dv }
        }

        let refined = parabolicRefine(centered, lag: chosenLag, energy: energy)
        let bpm = 60.0 * fs / refined
        return (bpm, clamp(chosenVal, 0, 1))
    }

    // MARK: - Nabiz (dayanikli: alt-pencere medyani + uyum)
    /// Sinyali ust uste binen alt pencerelere boler, her birinde HR tahmin eder
    /// ve medyan etrafinda uyumu olcer. Ilk saniyelerdeki gurultu/oturmamislik
    /// tek bir pencereyi bozsa bile toplam sonucu bozamaz; pencereler hic
    /// uyusmuyorsa olcum reddedilir (agreement dusuk doner).
    private func heartRateRobust(_ pulse: [Double], fs: Double) -> (bpm: Double, strength: Double, agreement: Double) {
        let n = pulse.count
        let winLen = Int(fs * 6.0)          // 6 sn pencere
        let hop = max(1, Int(fs * 2.0))     // 2 sn adim

        guard n >= winLen else {
            let g = heartRateByAutocorrelation(pulse, fs: fs)
            let ok = g.bpm >= 40 && g.bpm <= 200 && g.strength >= 0.4
            return (g.bpm, g.strength, ok ? 1.0 : 0.0)
        }

        var estimates: [(bpm: Double, strength: Double)] = []
        var start = 0
        while start + winLen <= n {
            let seg = Array(pulse[start..<(start + winLen)])
            let e = heartRateByAutocorrelation(seg, fs: fs)
            if e.bpm >= 40 && e.bpm <= 200 && e.strength >= 0.3 {
                estimates.append(e)
            }
            start += hop
        }
        guard estimates.count >= 2 else { return (0, 0, 0) }

        let med = median(estimates.map { $0.bpm })
        let tol = max(med * 0.10, 5.0)      // +-%10 (en az +-5 BPM)
        let inAgreement = estimates.filter { abs($0.bpm - med) <= tol }
        let agreement = Double(inAgreement.count) / Double(estimates.count)

        let finalBpm = median(inAgreement.map { $0.bpm })
        let strength = inAgreement.isEmpty ? 0 :
            inAgreement.map { $0.strength }.reduce(0, +) / Double(inAgreement.count)

        return (finalBpm, strength, agreement)
    }

    private func parabolicRefine(_ x: [Double], lag: Int, energy: Double) -> Double {
        func ac(_ l: Int) -> Double {
            guard l > 0, l < x.count else { return 0 }
            var acc = 0.0
            for i in 0..<(x.count - l) { acc += x[i] * x[i + l] }
            return acc / energy
        }
        let ym1 = ac(lag - 1), y0 = ac(lag), yp1 = ac(lag + 1)
        let denom = (ym1 - 2 * y0 + yp1)
        guard abs(denom) > 1e-9 else { return Double(lag) }
        let delta = 0.5 * (ym1 - yp1) / denom
        return Double(lag) + clamp(delta, -1, 1)
    }

    // MARK: - Tepe tespiti (HRV icin)
    private func detectPeaks(_ x: [Double], fs: Double, expectedBPM: Double) -> [Int] {
        guard x.count > 5 else { return [] }
        let absMean = mean(x.map { abs($0) })
        let std = standardDeviation(x)
        let threshold = max(absMean * 0.4, std * 0.3)

        let bpm = (expectedBPM > 30 && expectedBPM < 220) ? expectedBPM : 75
        let minDist = max(3, Int(fs * 60.0 / bpm * 0.6))

        var peaks: [Int] = []
        var last = -minDist
        for i in 2..<(x.count - 2) {
            if x[i] > x[i-1] && x[i] >= x[i-2] &&
               x[i] > x[i+1] && x[i] >= x[i+2] &&
               x[i] > threshold && (i - last) >= minDist {
                peaks.append(i); last = i
            }
        }
        return peaks
    }

    private func interbeatIntervals(peaks: [Int], fs: Double) -> [Double] {
        guard peaks.count >= 2 else { return [] }
        var ibis: [Double] = []
        for i in 1..<peaks.count {
            let ms = Double(peaks[i] - peaks[i-1]) / fs * 1000.0
            if ms > 300 && ms < 2000 { ibis.append(ms) }
        }
        guard !ibis.isEmpty else { return [] }
        let med = median(ibis)
        return ibis.filter { abs($0 - med) <= 0.3 * med }
    }

    private func hrvMetrics(_ ibis: [Double]) -> (rmssd: Double, sdnn: Double) {
        guard ibis.count >= 3 else { return (0, 0) }
        var sq = 0.0
        for i in 1..<ibis.count { let d = ibis[i] - ibis[i-1]; sq += d * d }
        let rmssd = sqrt(sq / Double(ibis.count - 1))
        return (rmssd, standardDeviation(ibis))
    }

    private func ibiStabilityScore(_ ibis: [Double]) -> Double {
        guard ibis.count >= 3 else { return 0 }
        let m = mean(ibis)
        guard m > 0 else { return 0 }
        let cov = standardDeviation(ibis) / m
        return clamp(1.0 - cov * 4.0, 0, 1)
    }

    // MARK: - Solunum hizi (baseline modulasyonu)
    private func respirationRate(_ x: [Double], fs: Double) -> Double {
        let baseline = bandpass(x, lowHz: respLowHz, highHz: respHighHz, fs: fs)
        var crossings = 0
        for i in 1..<baseline.count {
            if baseline[i-1] <= 0 && baseline[i] > 0 { crossings += 1 }
        }
        let seconds = Double(baseline.count) / fs
        guard seconds > 1 else { return 0 }
        let rr = Double(crossings) / seconds * 60.0
        return (rr >= 4 && rr <= 40) ? rr : 0
    }

    // MARK: - Kalite / SNR
    private func signalToNoise(pulse: [Double]) -> Double {
        guard pulse.count > 16 else { return 0 }
        let rms = sqrt(pulse.map { $0 * $0 }.reduce(0, +) / Double(pulse.count))
        let peak = pulse.map { abs($0) }.max() ?? 0
        guard peak > 1e-9 else { return 0 }
        return clamp((rms / peak) / 0.5, 0, 1)
    }

    private func signalQualityScore(dc: Double, perfusion: Double, snr: Double, acStrength: Double) -> Double {
        let finger = clamp((dc - 90.0) / 120.0, 0, 1)   // flas altinda parmak var mi
        let perf = clamp(perfusion / 3.0, 0, 1)
        return clamp(0.35 * finger + 0.25 * perf + 0.25 * snr + 0.15 * acStrength, 0, 1)
    }

    // MARK: - Kucuk istatistik yardimcilari
    private func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
    private func standardDeviation(_ v: [Double]) -> Double {
        guard v.count > 1 else { return 0 }
        let m = mean(v)
        return sqrt(v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count - 1))
    }
    private func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 0 ? (s[s.count/2 - 1] + s[s.count/2]) / 2 : s[s.count/2]
    }
    private func percentile(_ v: [Double], _ p: Double) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s[Int(clamp(p, 0, 1) * Double(s.count - 1))]
    }
    private func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(max(x, lo), hi) }
}
