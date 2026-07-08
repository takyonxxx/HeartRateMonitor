//
//  CameraService.swift
//  HeartRateMonitor
//
//  Kamera ve flaş kontrolü ile PPG sinyal yakalama
//  iPhone 16 Pro kamerası için optimize edilmiştir
//

import AVFoundation
import Combine
import UIKit

class CameraService: NSObject, ObservableObject {
    // MARK: - Publishers
    let ppgValuePublisher = PassthroughSubject<Double, Never>()          // canli dalga formu (gorsel)
    let rawSamplePublisher = PassthroughSubject<RawPPGSample, Never>()   // zaman damgali ham ornek (analiz)
    let signalQualityPublisher = PassthroughSubject<SignalQuality, Never>()
    @Published var previewLayer: AVCaptureVideoPreviewLayer?
    @Published var availableCameras: [CameraInfo] = []
    @Published var selectedCameraID: String = ""
    
    // MARK: - Private Properties
    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var device: AVCaptureDevice?
    private let processingQueue = DispatchQueue(label: "com.heartratemonitor.videoprocessing", qos: .userInteractive)
    
    // PPG sinyal işleme için
    private var previousRedValue: Double = 0
    private var previousGreenValue: Double = 0
    private var frameCount: Int = 0
    private var redValues: [Double] = []
    private var irValues: [Double] = [] // Yeşil kanalı IR proxy olarak kullan
    
    // Kalite metrikleri
    private var recentAmplitudes: [Double] = []
    private let qualityWindowSize = 30
    
    // MARK: - Initialization
    override init() {
        super.init()
        discoverCameras()
        loadSelectedCamera()
        setupCaptureSession()
    }
    
    // MARK: - Camera Discovery
    private func discoverCameras() {
        let deviceTypes: [AVCaptureDevice.DeviceType] = [
            .builtInWideAngleCamera,      // Ana kamera (önerilen)
            .builtInTelephotoCamera,      // Telefoto
            .builtInUltraWideCamera       // Ultra geniş
        ]
        
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .back
        )
        
        availableCameras = discoverySession.devices.filter { $0.hasTorch }.map { device in
            var name = "camera.generic"
            switch device.deviceType {
            case .builtInWideAngleCamera:
                name = "camera.main"
            case .builtInTelephotoCamera:
                name = "camera.tele"
            case .builtInUltraWideCamera:
                name = "camera.ultrawide"
            default:
                name = "camera.generic"
            }
            
            return CameraInfo(
                id: device.uniqueID,
                name: name,
                deviceType: device.deviceType,
                isRecommended: device.deviceType == .builtInWideAngleCamera
            )
        }
    }
    
    private func loadSelectedCamera() {
        let savedID = UserDefaults.standard.string(forKey: "selectedCameraID")
        
        if let savedID = savedID, availableCameras.contains(where: { $0.id == savedID }) {
            selectedCameraID = savedID
        } else {
            // Varsayılan olarak ana kamera seç (önerilen)
            if let wideCamera = availableCameras.first(where: { $0.isRecommended }) {
                selectedCameraID = wideCamera.id
            } else if let firstCamera = availableCameras.first {
                selectedCameraID = firstCamera.id
            }
        }
    }
    
    func saveSelectedCamera() {
        UserDefaults.standard.set(selectedCameraID, forKey: "selectedCameraID")
    }
    
    func switchCamera(to cameraID: String) {
        DispatchQueue.main.async { [weak self] in
            self?.selectedCameraID = cameraID
            self?.saveSelectedCamera()
            self?.objectWillChange.send()
        }
        
        // Kamera aktif ise yeniden başlat
        let wasRunning = captureSession?.isRunning ?? false
        stopCapture()
        setupCaptureSession()
        if wasRunning {
            startCapture()
        }
    }
    
    // MARK: - Public Methods
    func startCapture() {
        processingQueue.async { [weak self] in
            self?.captureSession?.startRunning()
            self?.enableTorch(true)
        }
    }
    
    func stopCapture() {
        processingQueue.async { [weak self] in
            self?.enableTorch(false)
            self?.captureSession?.stopRunning()
        }
        resetState()
    }
    
    // MARK: - Private Methods
    private func setupCaptureSession() {
        captureSession = AVCaptureSession()
        captureSession?.sessionPreset = .high
        
        // Kamera seçimi - iPhone 16 Pro için en iyi kamerayı seç
        guard let camera = selectBestCamera() else {
            print("Kamera bulunamadı")
            return
        }
        device = camera
        
        do {
            let input = try AVCaptureDeviceInput(device: camera)
            
            if captureSession?.canAddInput(input) == true {
                captureSession?.addInput(input)
            }
            
            // Video output ayarları
            videoOutput = AVCaptureVideoDataOutput()
            videoOutput?.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            videoOutput?.setSampleBufferDelegate(self, queue: processingQueue)
            videoOutput?.alwaysDiscardsLateVideoFrames = true
            
            if captureSession?.canAddOutput(videoOutput!) == true {
                captureSession?.addOutput(videoOutput!)
            }
            
            // Preview layer oluştur
            if let session = captureSession {
                let preview = AVCaptureVideoPreviewLayer(session: session)
                preview.videoGravity = .resizeAspectFill
                DispatchQueue.main.async { [weak self] in
                    self?.previewLayer = preview
                }
            }
            
            // Kamera ayarlarını optimize et
            try configureCameraForPPG(camera)
            
        } catch {
            print("Kamera kurulum hatası: \(error)")
        }
    }
    
    private func selectBestCamera() -> AVCaptureDevice? {
        // Seçili kamera ID'si varsa onu kullan
        if !selectedCameraID.isEmpty {
            if let selectedDevice = AVCaptureDevice(uniqueID: selectedCameraID) {
                print("✅ Seçili kamera kullanılıyor: \(selectedDevice.localizedName)")
                return selectedDevice
            }
        }
        
        // Aksi takdirde ana kamera (wide angle - önerilen) tercih et
        let deviceTypes: [AVCaptureDevice.DeviceType] = [
            .builtInWideAngleCamera,      // İlk tercih: ana kamera
            .builtInTelephotoCamera,
            .builtInUltraWideCamera
        ]
        
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .back
        )
        
        // Flaşı olan ve wide angle olan ilk cihazı seç
        if let wideCamera = discoverySession.devices.first(where: { 
            $0.hasTorch && $0.deviceType == .builtInWideAngleCamera 
        }) {
            print("✅ Ana kamera (wide angle) kullanılıyor")
            return wideCamera
        }
        
        // Yoksa flaşı olan herhangi bir cihazı seç
        return discoverySession.devices.first { $0.hasTorch }
    }
    
    private func configureCameraForPPG(_ camera: AVCaptureDevice) throws {
        try camera.lockForConfiguration()
        
        // Frame rate ayarı - PPG için 30 FPS yeterli
        camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        
        // Otomatik odaklama ve pozlama kilitle
        if camera.isFocusModeSupported(.locked) {
            camera.focusMode = .locked
        }
        
        if camera.isExposureModeSupported(.locked) {
            camera.exposureMode = .locked
        }
        
        // Beyaz dengesi kilitle
        if camera.isWhiteBalanceModeSupported(.locked) {
            camera.whiteBalanceMode = .locked
        }
        
        camera.unlockForConfiguration()
    }
    
    private func enableTorch(_ enabled: Bool) {
        guard let device = device, device.hasTorch else { return }
        
        do {
            try device.lockForConfiguration()
            
            if enabled {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            
            device.unlockForConfiguration()
        } catch {
            print("Flaş kontrol hatası: \(error)")
        }
    }
    
    private func resetState() {
        frameCount = 0
        redValues.removeAll()
        irValues.removeAll()
        recentAmplitudes.removeAll()
        previousRedValue = 0
        previousGreenValue = 0
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Gercek zaman damgasi (kare dususlerine karsi dogru ornekleme icin sart)
        let ptsSeconds = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds

        // Piksel verilerine eriş
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        
        let buffer = baseAddress.assumingMemoryBound(to: UInt8.self)
        
        // Merkez bölgeden ortalama renk değerlerini hesapla
        let (redAvg, greenAvg, blueAvg) = calculateAverageColors(
            buffer: buffer,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow
        )
        
        // PPG sinyali çıkar
        let ppgValue = extractPPGSignal(red: redAvg, green: greenAvg, blue: blueAvg)
        
        // Sinyal kalitesini değerlendir
        let quality = evaluateSignalQuality(red: redAvg, ppgValue: ppgValue)
        
        // Değerleri yayınla
        ppgValuePublisher.send(ppgValue)                                                   // canli gorsel
        rawSamplePublisher.send(RawPPGSample(red: redAvg, green: greenAvg, t: ptsSeconds)) // analiz
        signalQualityPublisher.send(quality)
        
        frameCount += 1
    }
    
    private func calculateAverageColors(buffer: UnsafeMutablePointer<UInt8>,
                                         width: Int,
                                         height: Int,
                                         bytesPerRow: Int) -> (Double, Double, Double) {
        // Merkez bölgeyi analiz et (parmak teması için)
        let centerX = width / 2
        let centerY = height / 2
        let sampleSize = min(width, height) / 4
        
        var totalRed: UInt64 = 0
        var totalGreen: UInt64 = 0
        var totalBlue: UInt64 = 0
        var sampleCount: UInt64 = 0
        
        let startX = centerX - sampleSize / 2
        let endX = centerX + sampleSize / 2
        let startY = centerY - sampleSize / 2
        let endY = centerY + sampleSize / 2
        
        for y in stride(from: startY, to: endY, by: 2) {
            for x in stride(from: startX, to: endX, by: 2) {
                let offset = y * bytesPerRow + x * 4
                
                // BGRA format
                totalBlue += UInt64(buffer[offset])
                totalGreen += UInt64(buffer[offset + 1])
                totalRed += UInt64(buffer[offset + 2])
                sampleCount += 1
            }
        }
        
        guard sampleCount > 0 else { return (0, 0, 0) }
        
        return (
            Double(totalRed) / Double(sampleCount),
            Double(totalGreen) / Double(sampleCount),
            Double(totalBlue) / Double(sampleCount)
        )
    }
    
    private func extractPPGSignal(red: Double, green: Double, blue: Double) -> Double {
        // PPG sinyali çıkarma
        // Kırmızı kanal kan hacmi değişimlerini gösterir
        // Yeşil kanal daha yüzeysel bilgi verir
        
        // R değerlerini sakla (R1, R2 hesabı için)
        redValues.append(red)
        irValues.append(green) // Yeşil kanalı IR proxy olarak kullan
        
        // Son 60 örneği tut (2 saniye @ 30fps)
        if redValues.count > 60 {
            redValues.removeFirst()
            irValues.removeFirst()
        }
        
        // AC ve DC bileşenlerini hesapla
        let redAC = red - previousRedValue
        previousRedValue = red * 0.1 + previousRedValue * 0.9 // Low-pass filter
        
        // Normalize edilmiş PPG değeri
        let normalizedPPG = redAC / max(red, 1.0) * 1000
        
        return normalizedPPG
    }
    
    private func evaluateSignalQuality(red: Double, ppgValue: Double) -> SignalQuality {
        // Sinyal kalitesi metrikleri
        
        // 1. Parmak algılama - kırmızı değer yeterince yüksek mi?
        let fingerDetected = red > 100
        
        guard fingerDetected else { return .poor }
        
        // 2. Sinyal amplitüdü
        recentAmplitudes.append(abs(ppgValue))
        if recentAmplitudes.count > qualityWindowSize {
            recentAmplitudes.removeFirst()
        }
        
        let avgAmplitude = recentAmplitudes.reduce(0, +) / Double(recentAmplitudes.count)
        
        // 3. Değişkenlik (çok fazla gürültü kötü)
        let variance = recentAmplitudes.map { pow($0 - avgAmplitude, 2) }.reduce(0, +) / Double(recentAmplitudes.count)
        let snr = avgAmplitude / max(sqrt(variance), 0.001) // Signal-to-noise ratio
        
        // Kalite sınıflandırması
        switch (avgAmplitude, snr) {
        case (3..., 2...):
            return .excellent
        case (2..., 1.5...):
            return .good
        case (1..., 1...):
            return .fair
        default:
            return .poor
        }
    }
    
    // R1 ve R2 değerlerini hesapla (Beer-Lambert modeli için)
    func calculateRatios() -> (r1: Double, r2: Double)? {
        guard redValues.count >= 30, irValues.count >= 30 else { return nil }
        
        // AC ve DC bileşenlerini hesapla
        let redDC = redValues.reduce(0, +) / Double(redValues.count)
        let irDC = irValues.reduce(0, +) / Double(irValues.count)
        
        let redAC = redValues.map { abs($0 - redDC) }.reduce(0, +) / Double(redValues.count)
        let irAC = irValues.map { abs($0 - irDC) }.reduce(0, +) / Double(irValues.count)
        
        guard redDC > 0, irDC > 0 else { return nil }
        
        // R = (AC_red/DC_red) / (AC_ir/DC_ir)
        let r1 = (redAC / redDC) / max(irAC / irDC, 0.001)
        
        // R2 için farklı dalga boylarından türetilmiş değer
        let r2 = sqrt(abs(r1)) * (redDC / max(irDC, 1.0))
        
        return (r1, r2)
    }
    
    // PPG verilerini dışa aktar (sinyal işleme için)
    func getPPGData() -> (red: [Double], ir: [Double]) {
        return (redValues, irValues)
    }
}

// MARK: - Camera Info
struct CameraInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let deviceType: AVCaptureDevice.DeviceType
    let isRecommended: Bool
}
