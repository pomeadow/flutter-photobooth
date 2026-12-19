import AVFoundation
import CoreImage
import Flutter
import UIKit

/// The photobooth's own iPad camera (2026-12-10), replacing the `camera`
/// plugin on iOS. The published plugin only discovers built-in cameras, so a
/// USB webcam could never be used, and its frame code reads iPad-only sensor
/// data that crashes with a webcam.
///
/// Follows Apple's "prefer an external camera" guidance: one discovery
/// session with `.external` (iPadOS 17+) and the built-in cameras; Dart
/// (`CameraChoice.pick`) picks external first, else the front camera, and
/// handles an empty list.
///
/// Channels (see `lib/services/camera/ios_camera_service.dart`):
/// - `photobooth/camera` (methods): `list`, `start {id, height}`,
///   `takePicture`, `stop`; native → Dart `error` (camera failed or was
///   unplugged).
/// - `photobooth/camera/frames` (events): BGRA preview frames for hand
///   gestures, at most ~10 per second, only while Dart listens.
final class PhotoboothCamera: NSObject, FlutterStreamHandler, FlutterTexture,
  AVCaptureVideoDataOutputSampleBufferDelegate
{
  private let channel: FlutterMethodChannel
  private let textures: FlutterTextureRegistry
  private let queue = DispatchQueue(label: "photobooth.camera")

  private var session: AVCaptureSession?
  private var device: AVCaptureDevice?
  private var photoOutput: AVCapturePhotoOutput?
  private var videoOutput: AVCaptureVideoDataOutput?
  private var textureId: Int64?
  private var observers: [NSObjectProtocol] = []
  private var rotationObservation: NSKeyValueObservation?
  private var rotationCoordinator: AnyObject?  // AVCaptureDevice.RotationCoordinator (iOS 17)
  private var photoDelegates: [PhotoDelegate] = []

  /// The newest frame, shared by the capture queue and the raster thread.
  private let lock = NSLock()
  private var latest: CVPixelBuffer?

  /// Dart's frame listener (main thread).
  private var eventSink: FlutterEventSink?

  /// Frame stream state ([queue]).
  private var streaming = false
  private var frameInFlight = false
  private var lastFrameSent = CFAbsoluteTime(0)
  private static let minFrameInterval = 0.1  // ~10 frames a second

  private lazy var ciContext = CIContext()

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "photobooth/camera", binaryMessenger: registrar.messenger())
    let instance = PhotoboothCamera(channel: channel, textures: registrar.textures())
    channel.setMethodCallHandler(instance.handle)
    FlutterEventChannel(name: "photobooth/camera/frames", binaryMessenger: registrar.messenger())
      .setStreamHandler(instance)
  }

  private init(channel: FlutterMethodChannel, textures: FlutterTextureRegistry) {
    self.channel = channel
    self.textures = textures
  }

  // MARK: - Methods

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "list":
      result(Self.listDevices())
    case "start":
      let args = call.arguments as? [String: Any]
      guard let id = args?["id"] as? String else {
        result(FlutterError(code: "args", message: "No camera id", details: nil))
        return
      }
      let height = args?["height"] as? Int ?? 1080
      start(id: id, height: height, result: result)
    case "takePicture":
      takePicture(result: result)
    case "stop":
      stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// One discovery session: external cameras (iPadOS 17+) and the built-in
  /// wide-angle cameras. Empty when nothing is connected.
  private static func listDevices() -> [[String: String]] {
    var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
    if #available(iOS 17.0, *) {
      types.insert(.external, at: 0)
    }
    let devices = AVCaptureDevice.DiscoverySession(
      deviceTypes: types, mediaType: .video, position: .unspecified
    ).devices
    return devices.map { device in
      let kind: String
      switch device.position {
      case .front: kind = "front"
      case .back: kind = "back"
      default: kind = "external"
      }
      return ["id": device.uniqueID, "name": device.localizedName, "kind": kind]
    }
  }

  private func start(id: String, height: Int, result: @escaping FlutterResult) {
    AVCaptureDevice.requestAccess(for: .video) { granted in
      guard granted else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "denied",
              message: "Camera access denied — allow it in Settings → Flutter Photobooth",
              details: nil))
        }
        return
      }
      self.queue.async {
        do {
          let size = try self.configure(id: id, height: height)
          DispatchQueue.main.async {
            let textureId = self.textures.register(self)
            self.textureId = textureId
            self.observeRotation()
            result([
              "textureId": textureId, "width": size.width, "height": size.height,
            ])
          }
        } catch {
          self.teardown()
          DispatchQueue.main.async {
            result(
              FlutterError(code: "start", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private struct StartError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }

  /// Builds and starts the session on [queue]. Every add is checked first:
  /// an external camera may not support everything a built-in one does.
  private func configure(id: String, height: Int) throws -> (width: Int, height: Int) {
    teardown()
    guard let device = AVCaptureDevice(uniqueID: id) else {
      throw StartError("Camera not found (unplugged?)")
    }
    let session = AVCaptureSession()
    session.beginConfiguration()

    let input = try AVCaptureDeviceInput(device: device)
    guard session.canAddInput(input) else {
      session.commitConfiguration()
      throw StartError("This camera can't be used")
    }
    session.addInput(input)

    let presets: [AVCaptureSession.Preset] =
      height > 1080 ? [.hd4K3840x2160, .hd1920x1080, .high]
      : height > 720 ? [.hd1920x1080, .high] : [.hd1280x720, .high]
    if let preset = presets.first(where: session.canSetSessionPreset) {
      session.sessionPreset = preset
    }

    let video = AVCaptureVideoDataOutput()
    video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    video.alwaysDiscardsLateVideoFrames = true
    video.setSampleBufferDelegate(self, queue: queue)
    guard session.canAddOutput(video) else {
      session.commitConfiguration()
      throw StartError("This camera can't stream video")
    }
    session.addOutput(video)

    // Photos: the photo output when the camera supports it, else the
    // newest video frame (see takePicture).
    let photo = AVCapturePhotoOutput()
    if session.canAddOutput(photo) {
      session.addOutput(photo)
      photoOutput = photo
    } else {
      photoOutput = nil
    }

    session.commitConfiguration()

    self.session = session
    self.device = device
    self.videoOutput = video
    watch(session: session, device: device)
    session.startRunning()

    let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
    return (Int(dims.width), Int(dims.height))
  }

  /// Keeps photos and frames upright in the landscape app.
  private func observeRotation() {
    guard let device = device else { return }
    if #available(iOS 17.0, *) {
      let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
      rotationCoordinator = coordinator
      apply(angle: coordinator.videoRotationAngleForHorizonLevelCapture)
      rotationObservation = coordinator.observe(
        \.videoRotationAngleForHorizonLevelCapture, options: [.new]
      ) { [weak self] coordinator, _ in
        let angle = coordinator.videoRotationAngleForHorizonLevelCapture
        self?.queue.async { self?.apply(angle: angle) }
      }
    } else {
      let orientation =
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation
        ?? .landscapeRight
      queue.async { self.apply(orientation: orientation) }
    }
  }

  @available(iOS 17.0, *)
  private func apply(angle: CGFloat) {
    for output in [videoOutput as AVCaptureOutput?, photoOutput] {
      guard let connection = output?.connection(with: .video),
        connection.isVideoRotationAngleSupported(angle)
      else { continue }
      connection.videoRotationAngle = angle
    }
  }

  private func apply(orientation: UIInterfaceOrientation) {
    let video: AVCaptureVideoOrientation
    switch orientation {
    case .landscapeLeft: video = .landscapeLeft
    case .portrait: video = .portrait
    case .portraitUpsideDown: video = .portraitUpsideDown
    default: video = .landscapeRight
    }
    for output in [videoOutput as AVCaptureOutput?, photoOutput] {
      guard let connection = output?.connection(with: .video),
        connection.isVideoOrientationSupported
      else { continue }
      connection.videoOrientation = video
    }
  }

  /// Tells Dart when the camera fails or is unplugged.
  private func watch(session: AVCaptureSession, device: AVCaptureDevice) {
    let center = NotificationCenter.default
    observers.append(
      center.addObserver(
        forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main
      ) { [weak self] note in
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? Error
        self?.report("Camera error: \(error?.localizedDescription ?? "unknown")")
      })
    observers.append(
      center.addObserver(
        forName: AVCaptureDevice.wasDisconnectedNotification, object: device, queue: .main
      ) { [weak self] _ in
        self?.report("Camera disconnected")
      })
  }

  private func report(_ message: String) {
    channel.invokeMethod("error", arguments: message)
  }

  private func takePicture(result: @escaping FlutterResult) {
    queue.async {
      if let photo = self.photoOutput, self.session?.isRunning == true {
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        let delegate = PhotoDelegate { [weak self] data, error in
          DispatchQueue.main.async {
            if let data = data {
              result(FlutterStandardTypedData(bytes: data))
            } else {
              // The photo output failed: fall back to the newest frame.
              self?.frameJpeg(result: result, cause: error)
            }
          }
        }
        delegate.onFinish = { [weak self, weak delegate] in
          self?.queue.async { self?.photoDelegates.removeAll { $0 === delegate } }
        }
        self.photoDelegates.append(delegate)
        photo.capturePhoto(with: settings, delegate: delegate)
      } else {
        DispatchQueue.main.async { self.frameJpeg(result: result, cause: nil) }
      }
    }
  }

  /// The newest video frame as JPEG (cameras without a photo output).
  private func frameJpeg(result: @escaping FlutterResult, cause: Error?) {
    lock.lock()
    let buffer = latest
    lock.unlock()
    guard let buffer = buffer,
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let data = ciContext.jpegRepresentation(
        of: CIImage(cvPixelBuffer: buffer), colorSpace: colorSpace,
        options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.92])
    else {
      result(
        FlutterError(
          code: "capture",
          message: cause?.localizedDescription ?? "No camera image yet", details: nil))
      return
    }
    result(FlutterStandardTypedData(bytes: data))
  }

  private func stop() {
    queue.sync { self.teardown() }
  }

  /// Stops and forgets the session (on [queue], or before it exists).
  private func teardown() {
    session?.stopRunning()
    session = nil
    device = nil
    photoOutput = nil
    videoOutput?.setSampleBufferDelegate(nil, queue: nil)
    videoOutput = nil
    frameInFlight = false
    lock.lock()
    latest = nil
    lock.unlock()
    let observers = self.observers
    self.observers = []
    // Texture and rotation state live on the main thread.
    DispatchQueue.main.async {
      observers.forEach(NotificationCenter.default.removeObserver)
      self.rotationObservation = nil
      self.rotationCoordinator = nil
      if let textureId = self.textureId {
        self.textures.unregisterTexture(textureId)
        self.textureId = nil
      }
    }
  }

  // MARK: - Preview texture

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let buffer = latest else { return nil }
    return Unmanaged.passRetained(buffer)
  }

  // MARK: - Frames

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    lock.lock()
    latest = buffer
    lock.unlock()
    DispatchQueue.main.async {
      if let textureId = self.textureId { self.textures.textureFrameAvailable(textureId) }
    }
    sendFrame(buffer)
  }

  /// Sends [buffer] to Dart while it listens, at most ~10 a second and one at
  /// a time (on [queue]). Only the pixels: no sensor data (a webcam has none).
  private func sendFrame(_ buffer: CVPixelBuffer) {
    guard streaming, !frameInFlight else { return }
    let now = CFAbsoluteTimeGetCurrent()
    guard now - lastFrameSent >= Self.minFrameInterval,
      CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
      CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess
    else { return }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
    let frame: [String: Any] = [
      "width": width,
      "height": height,
      "bytesPerRow": bytesPerRow,
      "bytes": FlutterStandardTypedData(bytes: Data(bytes: base, count: bytesPerRow * height)),
    ]
    frameInFlight = true
    lastFrameSent = now
    DispatchQueue.main.async {
      self.eventSink?(frame)
      self.queue.async { self.frameInFlight = false }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    eventSink = events
    queue.async { self.streaming = true }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    queue.async { self.streaming = false }
    return nil
  }
}

/// One photo's callbacks (AVFoundation holds its delegate weakly).
private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
  init(completion: @escaping (Data?, Error?) -> Void) {
    self.completion = completion
  }

  private let completion: (Data?, Error?) -> Void
  var onFinish: (() -> Void)?

  func photoOutput(
    _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto,
    error: Error?
  ) {
    completion(error == nil ? photo.fileDataRepresentation() : nil, error)
    onFinish?()
  }
}
