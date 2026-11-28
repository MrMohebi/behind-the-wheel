import AVFoundation
import CoreImage
import Foundation
import ImageIO

struct CameraInfo: Identifiable, Hashable {
    let id: String
    let name: String
}

/// Owns the capture session. Frames arrive on `videoQueue`, as BGRA pixel buffers.
final class CameraService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let videoQueue = DispatchQueue(label: "behindthewheel.video", qos: .userInitiated)
    private let sessionQueue = DispatchQueue(label: "behindthewheel.session")
    private let output = AVCaptureVideoDataOutput()
    private var currentDeviceID: String?

    /// Developer option: feed this image instead of the camera (re-read when the file changes).
    var testImage: URL?
    private var testTimer: DispatchSourceTimer?

    /// Called on `videoQueue` for every frame.
    var onFrame: ((CVPixelBuffer, Date) -> Void)?
    /// Called on the main queue: the camera started (with its name) or failed (with an error).
    var onState: ((_ running: Bool, _ detail: String) -> Void)?

    static func availableCameras() -> [CameraInfo] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                         mediaType: .video, position: .unspecified)
            .devices.map { CameraInfo(id: $0.uniqueID, name: $0.localizedName) }
    }

    static var permission: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { done(ok) } }
    }

    func start(deviceID: String?) {
        if let url = testImage { return startTestFeed(url) }
        sessionQueue.async { [self] in
            if session.isRunning, currentDeviceID == (deviceID ?? currentDeviceID) { return }
            do {
                try configure(deviceID: deviceID)
                session.startRunning()
                let name = (session.inputs.first as? AVCaptureDeviceInput)?.device.localizedName ?? "Camera"
                DispatchQueue.main.async { self.onState?(true, name) }
            } catch {
                DispatchQueue.main.async { self.onState?(false, error.localizedDescription) }
            }
        }
    }

    func stop() {
        if testImage != nil {
            testTimer?.cancel()
            testTimer = nil
            DispatchQueue.main.async { self.onState?(false, "Camera off") }
            return
        }
        sessionQueue.async { [self] in
            guard session.isRunning else { return }
            session.stopRunning()
            DispatchQueue.main.async { self.onState?(false, "Camera off") }
        }
    }

    private func startTestFeed(_ url: URL) {
        guard testTimer == nil else { return }
        var cached: (Date, CVPixelBuffer)?
        let t = DispatchSource.makeTimerSource(queue: videoQueue)
        t.schedule(deadline: .now(), repeating: .milliseconds(66))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil
            if cached == nil || cached?.0 != mtime, let mtime, let pb = CameraService.pixelBuffer(from: url) {
                cached = (mtime, pb)
            }
            if let pb = cached?.1 { self.onFrame?(pb, Date()) }
        }
        t.resume()
        testTimer = t
        DispatchQueue.main.async { self.onState?(true, "Test image \(url.lastPathComponent)") }
    }

    static func pixelBuffer(from url: URL) -> CVPixelBuffer? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let pb = FaceAnalyzer.makeBuffer(img.width, img.height) else { return nil }
        CIContext().render(CIImage(cgImage: img), to: pb, bounds: CGRect(x: 0, y: 0, width: img.width, height: img.height),
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return pb
    }

    private func pickDevice(_ id: String?) -> AVCaptureDevice? {
        if let id, let d = AVCaptureDevice(uniqueID: id) { return d }
        // Prefer the built-in camera over an iPhone or external camera.
        let all = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                                   mediaType: .video, position: .unspecified).devices
        return all.first { $0.deviceType == .builtInWideAngleCamera } ?? AVCaptureDevice.default(for: .video) ?? all.first
    }

    private func configure(deviceID: String?) throws {
        guard let device = pickDevice(deviceID) else {
            throw NSError(domain: "Camera", code: 1, userInfo: [NSLocalizedDescriptionKey: "No camera found"])
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for input in session.inputs { session.removeInput(input) }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            throw NSError(domain: "Camera", code: 2, userInfo: [NSLocalizedDescriptionKey: "Can't use \(device.localizedName)"])
        }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        if !session.outputs.contains(output) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: videoQueue)
            if session.canAddOutput(output) { session.addOutput(output) }
        }
        // 15 frames a second is plenty and uses less power than 30.
        if (try? device.lockForConfiguration()) != nil {
            if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }) {
                device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 15)
                device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 15)
            }
            device.unlockForConfiguration()
        }
        currentDeviceID = device.uniqueID
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(pb, Date())
    }
}
