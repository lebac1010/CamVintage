import AVFoundation
import AppTrackingTransparency
import CoreLocation
import Flutter
import ImageIO
import Photos
import StoreKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var reel: Reel?
  private var phone: Phone?
  private var lens: Lens?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Large screens, like that of an opened iPhone Duo, turn with the phone and are filled whichever way they are held.
  /// On the others the app is built to stand upright.
  override func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
    Screen.turns(window?.windowScene) ? .all : .portrait
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HienNative") else { return }
    let messenger = registrar.messenger()
    let reel = Reel()
    let phone = Phone()
    let lens = Lens()
    FlutterMethodChannel(name: "hien/lens", binaryMessenger: messenger).setMethodCallHandler(lens.handle)
    self.lens = lens
    FlutterMethodChannel(name: "hien/reel", binaryMessenger: messenger).setMethodCallHandler(reel.handle)
    let channel = FlutterMethodChannel(name: "hien/phone", binaryMessenger: messenger)
    channel.setMethodCallHandler(phone.handle)
    let screen = FlutterMethodChannel(name: "hien/screen", binaryMessenger: messenger)
    screen.setMethodCallHandler { _, result in result(Screen.side) }
    Screen.told = { screen.invokeMethod("side", arguments: Screen.side) }
    Arrivals.shared.told = { channel.invokeMethod("arrived", arguments: nil) }
    self.reel = reel
    self.phone = phone
  }
}

enum Screen {
  static var told: (() -> Void)?

  static func turns(_ s: UIWindowScene?) -> Bool {
    guard let b = s?.screen.bounds else { return false }
    return min(b.width, b.height) >= 600
  }

  /// Which way the picture on the screen stands, counted like Flutter's DeviceOrientation. Nothing where it never turns.
  static var side: Int? {
    guard let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first, turns(s) else { return nil }
    switch s.interfaceOrientation {
    case .landscapeRight: return 1  // The phone itself is turned to the left then.
    case .portraitUpsideDown: return 2
    case .landscapeLeft: return 3
    default: return 0
    }
  }
}

struct Trouble: LocalizedError {
  let text: String
  init(_ text: String) { self.text = text }
  var errorDescription: String? { text }
}

/// Frames and sound in, frames and sound out. All picture work happens in Dart.
final class Reel {
  private let pool = DispatchQueue(label: "hien.reel", qos: .userInitiated, attributes: .concurrent, autoreleaseFrequency: .workItem)
  private let lock = NSLock()
  private var decoders: [Int: Decoder] = [:]
  private var encoders: [Int: Encoder] = [:]
  private var ids = 0

  private func locked<T>(_ f: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return f()
  }

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    guard ["probe", "open", "frame", "close", "pcm", "encode", "push", "finish", "cancel"].contains(call.method) else {
      return result(FlutterMethodNotImplemented)
    }
    pool.async {
      do {
        let r = try self.work(call.method, a)
        DispatchQueue.main.async { result(r) }
      } catch {
        DispatchQueue.main.async { result(FlutterError(code: "reel", message: error.localizedDescription, details: nil)) }
      }
    }
  }

  private func work(_ method: String, _ a: [String: Any]) throws -> Any? {
    func int(_ k: String) throws -> Int {
      guard let n = a[k] as? NSNumber else { throw Trouble("Thiếu \(k)") }
      return n.intValue
    }
    func text(_ k: String) throws -> String {
      guard let s = a[k] as? String else { throw Trouble("Thiếu \(k)") }
      return s
    }
    switch method {
    case "probe":
      return try Reel.probe(try text("path"))
    case "open":
      let d = try Decoder(try text("path"), side: try int("side"))
      return locked { () -> Int in
        ids += 1
        decoders[ids] = d
        return ids
      }
    case "frame":
      let id = try int("id")
      return try locked { decoders[id] }?.frame(us: Int64(try int("us")))
    case "close":
      let id = try int("id")
      _ = locked { decoders.removeValue(forKey: id) }
      return nil
    case "pcm":
      return try Reel.pcm(try text("path"), try text("out"), from: Int64(try int("from")), to: Int64(try int("to")))
    case "encode":
      let e = try Encoder(try text("path"), w: try int("w"), h: try int("h"), fps: try int("fps"), rate: try int("rate"), pcm: a["pcm"] as? String,
        at: (a["at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }, place: a["place"] as? [Double])
      return locked { () -> Int in
        ids += 1
        encoders[ids] = e
        return ids
      }
    case "push":
      let id = try int("id")
      guard let e = locked({ encoders[id] }), let d = a["rgba"] as? FlutterStandardTypedData else { throw Trouble("Đã đóng") }
      try e.push(d.data)
      return nil
    case "finish":
      let id = try int("id")
      guard let e = locked({ encoders.removeValue(forKey: id) }) else { throw Trouble("Đã đóng") }
      try e.finish()
      return nil
    default:
      let id = try int("id")
      locked { encoders.removeValue(forKey: id) }?.cancel()
      return nil
    }
  }

  static func probe(_ path: String) throws -> [String: Any] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let v = asset.tracks(withMediaType: .video).first else { throw Trouble("Tệp không có hình") }
    let s = v.naturalSize.applying(v.preferredTransform)
    return [
      "w": Double(abs(s.width)), "h": Double(abs(s.height)), "seconds": asset.duration.seconds.isFinite ? asset.duration.seconds : 0,
      "fps": Double(v.nominalFrameRate > 0 ? v.nominalFrameRate : 30), "sound": !asset.tracks(withMediaType: .audio).isEmpty,
    ]
  }

  /// Decodes sound to interleaved 16-bit stereo at 44.1 kHz. Returns the number of stereo samples written.
  static func pcm(_ path: String, _ out: String, from: Int64, to: Int64) throws -> Int {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = asset.tracks(withMediaType: .audio).first else { return 0 }
    let reader = try AVAssetReader(asset: asset)
    let start = CMTime(value: from, timescale: 1_000_000)
    reader.timeRange = CMTimeRange(start: start, end: CMTime(value: to, timescale: 1_000_000))
    let o = AVAssetReaderTrackOutput(track: track, outputSettings: Encoder.pcmSettings)
    o.alwaysCopiesSampleData = false
    guard reader.canAdd(o) else { throw Trouble("Không đọc được tiếng") }
    reader.add(o)
    guard reader.startReading() else { throw reader.error ?? Trouble("Không đọc được tiếng") }
    FileManager.default.createFile(atPath: out, contents: nil)
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: out))
    defer { try? file.close() }
    let want = Int((to - from) * 44100 / 1_000_000)
    var written = 0
    var first = true
    var skip = 0
    while written < want, let s = o.copyNextSampleBuffer() {
      guard let b = CMSampleBufferGetDataBuffer(s) else { continue }
      let n = CMBlockBufferGetDataLength(b)
      guard n > 0 else { continue }
      if first {
        first = false
        // Sound that begins after the requested start is padded with silence so it stays in step; a packet that begins before it loses its head.
        let gap = Int(((CMSampleBufferGetPresentationTimeStamp(s) - start).seconds * 44100).rounded())
        let lead = min(want, max(0, gap))
        if lead > 0 {
          try file.write(contentsOf: Data(count: lead * 4))
          written = lead
        }
        skip = max(0, -gap)
      }
      var d = Data(count: n)
      let status = d.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }
      guard status == kCMBlockBufferNoErr else { throw Trouble("Không đọc được tiếng") }
      let from = min(skip, n / 4)
      skip -= from
      let keep = min(n / 4 - from, want - written)
      try file.write(contentsOf: d.dropFirst(from * 4).prefix(keep * 4))
      written += keep
    }
    if reader.status == .failed { throw reader.error ?? Trouble("Không đọc được tiếng") }
    reader.cancelReading()
    return written
  }
}

final class Decoder {
  private let maker: AVAssetImageGenerator
  private let lock = NSLock()
  private let length: CMTime

  init(_ path: String, side: Int) throws {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let v = asset.tracks(withMediaType: .video).first else { throw Trouble("Tệp không có hình") }
    length = asset.duration
    maker = AVAssetImageGenerator(asset: asset)
    maker.appliesPreferredTrackTransform = true
    maker.maximumSize = CGSize(width: side, height: side)
    let half = CMTime(seconds: 0.5 / Double(max(24, v.nominalFrameRate)), preferredTimescale: 60000)
    maker.requestedTimeToleranceBefore = half
    maker.requestedTimeToleranceAfter = half
  }

  func frame(us: Int64) throws -> [String: Any] {
    lock.lock()
    defer { lock.unlock() }
    let last = CMTimeSubtract(length, CMTime(value: 20, timescale: 1000))
    let t = CMTimeMaximum(.zero, CMTimeMinimum(CMTime(value: us, timescale: 1_000_000), last))
    let im: CGImage
    do {
      im = try maker.copyCGImage(at: t, actualTime: nil)
    } catch {
      // The tail of some files has no frame inside the tolerance: take the nearest earlier one.
      let keep = maker.requestedTimeToleranceBefore
      maker.requestedTimeToleranceBefore = .positiveInfinity
      defer { maker.requestedTimeToleranceBefore = keep }
      im = try maker.copyCGImage(at: t, actualTime: nil)
    }
    let w = max(2, im.width / 2 * 2)
    let h = max(2, im.height / 2 * 2)
    var d = Data(count: w * h * 4)
    try d.withUnsafeMutableBytes { p in
      guard
        let c = CGContext(
          data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
      else { throw Trouble("Không đủ bộ nhớ") }
      c.interpolationQuality = .medium
      c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h))
      // noneSkipLast leaves the fourth byte undefined; Dart reads it as opacity.
      let b = p.bindMemory(to: UInt8.self)
      var i = 3
      while i < b.count {
        b[i] = 255
        i += 4
      }
    }
    return ["w": w, "h": h, "rgba": FlutterStandardTypedData(bytes: d)]
  }
}

final class Encoder {
  static let pcmSettings: [String: Any] = [
    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16,
    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
  ]
  private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
  private let writer: AVAssetWriter
  private let video: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private var sound: AVAssetWriterInput?
  private let feed = DispatchGroup()
  private let path: String
  private let w: Int
  private let h: Int
  private let fps: Int
  private var n: Int64 = 0
  private let lock = NSLock()
  private var stopped = false
  /// Guards the end of the sound against a cancel from another thread.
  private let gate = NSLock()
  private var soundOver = true

  init(_ path: String, w: Int, h: Int, fps: Int, rate: Int, pcm: String?, at: Date?, place: [Double]?) throws {
    self.path = path
    self.w = w
    self.h = h
    self.fps = fps
    try? FileManager.default.removeItem(atPath: path)
    writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: path), fileType: .mp4)
    video = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
        AVVideoColorPropertiesKey: [
          AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
          AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: rate, AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalKey: fps],
      ])
    video.expectsMediaDataInRealTime = false
    writer.metadata = Encoder.note(at, place)
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: video,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
      ])
    guard writer.canAdd(video) else { throw Trouble("Máy không nén được cỡ này") }
    writer.add(video)
    if pcm != nil {
      let s = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000])
      s.expectsMediaDataInRealTime = false
      if writer.canAdd(s) {
        writer.add(s)
        sound = s
      }
    }
    guard writer.startWriting() else { throw writer.error ?? Trouble("Không ghi được video") }
    writer.startSession(atSourceTime: .zero)
    if let pcm = pcm, let s = sound {
      do {
        try feedSound(pcm, s)
      } catch {
        writer.cancelWriting()
        try? FileManager.default.removeItem(atPath: path)
        throw error
      }
    }
  }

  /// When and where, so the photo library files the film under the day it was taken.
  private static func note(_ at: Date?, _ place: [Double]?) -> [AVMetadataItem] {
    func item(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
      let m = AVMutableMetadataItem()
      m.identifier = id
      m.value = value as NSString
      m.dataType = kCMMetadataBaseDataType_UTF8 as String
      return m
    }
    var all: [AVMetadataItem] = []
    if let at = at { all.append(item(.quickTimeMetadataCreationDate, ISO8601DateFormatter().string(from: at))) }
    if let p = place, p.count == 2 {
      all.append(item(.quickTimeMetadataLocationISO6709, String(format: "%+08.4f%+09.4f/", locale: Locale(identifier: "en_US_POSIX"), p[0], p[1])))
    }
    return all
  }

  /// Sound runs on its own queue: the writer interleaves, so either input may have to wait for the other.
  private func feedSound(_ pcm: String, _ input: AVAssetWriterInput) throws {
    let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: pcm))
    var asbd = AudioStreamBasicDescription(
      mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
      mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
    var made: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(
      allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &made)
    guard let format = made else { throw Trouble("Không nén được tiếng") }
    var at: Int64 = 0
    soundOver = false
    feed.enter()
    input.requestMediaDataWhenReady(on: DispatchQueue(label: "hien.sound")) {
      self.gate.lock()
      defer { self.gate.unlock() }
      while !self.soundOver && self.writer.status == .writing && input.isReadyForMoreMediaData {
        let d = file.readData(ofLength: 4096 * 4)
        let count = d.count / 4
        guard count > 0, let s = Encoder.sample(d.prefix(count * 4), format, at), input.append(s) else {
          try? file.close()
          self.endSound()
          return
        }
        at += Int64(count)
      }
    }
  }

  /// Call with [gate] held. Leaves the group exactly once, whoever gets here first.
  private func endSound() {
    guard !soundOver else { return }
    soundOver = true
    if writer.status == .writing { sound?.markAsFinished() }
    feed.leave()
  }

  private static func sample(_ d: Data, _ format: CMAudioFormatDescription, _ at: Int64) -> CMSampleBuffer? {
    var made: CMBlockBuffer?
    guard
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: d.count, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: d.count,
        flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &made) == kCMBlockBufferNoErr, let block = made
    else { return nil }
    let copied = d.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: d.count) }
    guard copied == kCMBlockBufferNoErr else { return nil }
    var out: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
      allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: d.count / 4, presentationTimeStamp: CMTime(value: at, timescale: 44100),
      packetDescriptions: nil, sampleBufferOut: &out)
    return out
  }

  func push(_ rgba: Data) throws {
    lock.lock()
    defer { lock.unlock() }
    guard !stopped else { throw Trouble("Đã dừng") }
    guard rgba.count == w * h * 4 else { throw Trouble("Khung hình sai cỡ") }
    while !video.isReadyForMoreMediaData {
      guard writer.status == .writing else { throw writer.error ?? Trouble("Không ghi được video") }
      Thread.sleep(forTimeInterval: 0.004)
    }
    var pb: CVPixelBuffer?
    guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let b = pb else { throw Trouble("Không đủ bộ nhớ") }
    CVPixelBufferLockBaseAddress(b, [])
    let row = CVPixelBufferGetBytesPerRow(b)
    let to = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
    rgba.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
      let from = p.bindMemory(to: UInt8.self).baseAddress!
      for y in 0..<h {
        var s = from + y * w * 4
        var d = to + y * row
        for _ in 0..<w {
          d[0] = s[2]
          d[1] = s[1]
          d[2] = s[0]
          d[3] = 255
          s += 4
          d += 4
        }
      }
    }
    CVPixelBufferUnlockBaseAddress(b, [])
    // Said out loud, or the writer takes the numbers for BT.709 and every film comes out paler than its preview.
    CVBufferSetAttachment(b, kCVImageBufferCGColorSpaceKey, Encoder.srgb, .shouldPropagate)
    CVBufferSetAttachment(b, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
    CVBufferSetAttachment(b, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
    guard adaptor.append(b, withPresentationTime: CMTime(value: n, timescale: CMTimeScale(fps))) else { throw writer.error ?? Trouble("Không ghi được khung hình") }
    n += 1
  }

  func finish() throws {
    lock.lock()
    defer { lock.unlock() }
    guard !stopped else { throw Trouble("Đã dừng") }
    stopped = true
    if writer.status == .writing { video.markAsFinished() }
    // A writer that broke down stops asking for sound, so do not wait for it for ever.
    while feed.wait(timeout: .now() + .milliseconds(200)) == .timedOut {
      guard writer.status != .writing else { continue }
      gate.lock()
      endSound()
      gate.unlock()
    }
    guard writer.status == .writing else {
      let why = writer.error
      try? FileManager.default.removeItem(atPath: path)
      throw why ?? Trouble("Không ghi được video")
    }
    writer.endSession(atSourceTime: CMTime(value: n, timescale: CMTimeScale(fps)))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else {
      try? FileManager.default.removeItem(atPath: path)
      throw writer.error ?? Trouble("Không ghi được video")
    }
  }

  func cancel() {
    lock.lock()
    defer { lock.unlock() }
    guard !stopped else { return }
    stopped = true
    gate.lock()
    endSound()
    writer.cancelWriting()
    gate.unlock()
    try? FileManager.default.removeItem(atPath: path)
  }
}

/// Rough position, asked for only once the person has switched it on.
final class Phone: NSObject, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private var waiting: FlutterResult?

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "where":
      waiting?(nil)
      waiting = result
      manager.delegate = self
      manager.desiredAccuracy = kCLLocationAccuracyKilometer
      switch manager.authorizationStatus {
      case .notDetermined: manager.requestWhenInUseAuthorization()
      case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
      default: refuse()
      }
    case "arrival": result(Arrivals.shared.take())
    // A long export keeps the screen awake; iOS lets nobody draw from behind.
    case "work":
      UIApplication.shared.isIdleTimerDisabled = true
      result(nil)
    case "rest":
      UIApplication.shared.isIdleTimerDisabled = false
      result(nil)
    case "networks":
      let many = (call.arguments as? [String: Any])?["many"] as? Bool ?? false
      guard !many, let u = URL(string: "instagram://library"), UIApplication.shared.canOpenURL(u), let i = icon() else { return result([String: Any]()) }
      result([Phone.instagram: FlutterStandardTypedData(bytes: i)])
    case "send":
      let a = call.arguments as? [String: Any] ?? [:]
      guard a["to"] as? String == Phone.instagram, let f = (a["files"] as? [String])?.first else { return result(false) }
      hand(URL(fileURLWithPath: f), video: (a["mime"] as? String ?? "").hasPrefix("video"), result)
    case "version": result(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    case "settings":
      if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
      result(nil)
    case "taken":
      guard let path = (call.arguments as? [String: Any])?["path"] as? String else { return result(nil) }
      DispatchQueue.global(qos: .userInitiated).async {
        let d = Phone.taken(URL(fileURLWithPath: path))
        DispatchQueue.main.async { result(d.map { Int($0.timeIntervalSince1970 * 1000) }) }
      }
    case "mail":
      let a = call.arguments as? [String: Any]
      var u = URLComponents()
      u.scheme = "mailto"
      u.path = a?["to"] as? String ?? ""
      u.queryItems = ["subject", "body"].map { URLQueryItem(name: $0, value: a?[$0] as? String) }
      // A plus sign would otherwise arrive as a space in some mail apps.
      u.percentEncodedQuery = u.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
      guard let url = u.url else { return result(false) }
      UIApplication.shared.open(url) { result($0) }
    case "store":
      // A button has to do something each time: iOS shows its own card only now and then.
      if (call.arguments as? [String: Any])?["page"] as? Bool == true, let u = URL(string: "https://apps.apple.com/app/id1152796168?action=write-review") {
        UIApplication.shared.open(u) { result($0) }
        return
      }
      guard let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else {
        result(false)
        return
      }
      SKStoreReviewController.requestReview(in: s)
      result(true)
    case "requestReview":
      guard let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else {
        result("unavailable")
        return
      }
      SKStoreReviewController.requestReview(in: s)
      result("submitted")
    case "requestATT":
      func label(_ st: ATTrackingManager.AuthorizationStatus) -> String {
        switch st {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "notDetermined"
        @unknown default: return "denied"
        }
      }
      let current = ATTrackingManager.trackingAuthorizationStatus
      if current != .notDetermined {
        result(label(current))
        return
      }
      DispatchQueue.main.async {
        guard UIApplication.shared.applicationState == .active else {
          result("notDetermined")
          return
        }
        ATTrackingManager.requestTrackingAuthorization { status in
          DispatchQueue.main.async { result(label(status)) }
        }
      }
    default: result(FlutterMethodNotImplemented)
    }
  }

  /// When a picture or film was made, as written inside it.
  private static func taken(_ u: URL) -> Date? {
    if let src = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(src) > 0 {
      let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
      let exif = p?[kCGImagePropertyExifDictionary] as? [CFString: Any], tiff = p?[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
      guard let t = (exif?[kCGImagePropertyExifDateTimeOriginal] ?? tiff?[kCGImagePropertyTIFFDateTime]) as? String else { return nil }
      let f = DateFormatter()
      f.locale = Locale(identifier: "en_US_POSIX")
      f.dateFormat = "yyyy:MM:dd HH:mm:ss"
      return f.date(from: t)
    }
    return AVURLAsset(url: u).creationDate?.dateValue
  }

  static let instagram = "com.instagram.android"

  private func icon() -> Data? {
    let c = UIImage.SymbolConfiguration(pointSize: 64, weight: .regular)
    guard let mark = UIImage(systemName: "camera", withConfiguration: c)?.withTintColor(.white, renderingMode: .alwaysOriginal) else { return nil }
    // On a tile of its own, so it shows on light and dark pages.
    let r = CGRect(x: 0, y: 0, width: 108, height: 108), k = min(1, 68 / max(mark.size.width, mark.size.height))
    let size = CGSize(width: mark.size.width * k, height: mark.size.height * k)
    return UIGraphicsImageRenderer(size: r.size).pngData { _ in
      UIColor(red: 0.84, green: 0.16, blue: 0.46, alpha: 1).setFill()
      UIBezierPath(roundedRect: r, cornerRadius: 26).fill()
      mark.draw(in: CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
    }
  }

  /// Instagram opens a picture from the photo library, so the print goes there first.
  private func hand(_ file: URL, video: Bool, _ result: @escaping FlutterResult) {
    func no() { DispatchQueue.main.async { result(false) } }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { s in
      guard s == .authorized || s == .limited else { return no() }
      var id: String?
      PHPhotoLibrary.shared().performChanges({
        let r = video ? PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file) : PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: file)
        id = r?.placeholderForCreatedAsset?.localIdentifier
      }, completionHandler: { ok, _ in
        guard ok, let id = id, let q = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let u = URL(string: "instagram://library?LocalIdentifier=\(q)") else { return no() }
        DispatchQueue.main.async { UIApplication.shared.open(u, options: [:]) { result($0) } }
      })
    }
  }

  private func answer(_ v: Any?) {
    waiting?(v)
    waiting = nil
  }

  private func refuse() { answer(FlutterError(code: "denied", message: "Chưa được cấp quyền", details: nil)) }

  func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
    guard waiting != nil else { return }
    switch m.authorizationStatus {
    case .notDetermined: break
    case .authorizedAlways, .authorizedWhenInUse: m.requestLocation()
    default: refuse()
    }
  }

  func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
    answer(l.last.map { [$0.coordinate.latitude, $0.coordinate.longitude] })
  }

  func locationManager(_ m: CLLocationManager, didFailWithError error: Error) { answer(nil) }
}

/// Why the app was opened: an icon shortcut, or a picture from another app.
final class Arrivals {
  static let shared = Arrivals()
  private var waiting = [[String: Any]]()
  var told: (() -> Void)?

  /// One reason at a time; when there are more, Dart is told to come back.
  func take() -> [String: Any]? {
    guard !waiting.isEmpty else { return nil }
    let first = waiting.removeFirst()
    if !waiting.isEmpty { DispatchQueue.main.async { self.told?() } }
    return first
  }

  func put(_ m: [String: Any]) {
    // Two shares before anyone looked: the second joins the first.
    if let new = m["files"] as? [String], let i = waiting.firstIndex(where: { $0["files"] != nil }), let old = waiting[i]["files"] as? [String] {
      waiting[i]["files"] = old + new
      waiting[i]["sent"] = (waiting[i]["sent"] as? Int ?? old.count) + (m["sent"] as? Int ?? new.count)
    } else {
      // Of several places to go, only the last one asked for counts.
      if m["files"] == nil { waiting.removeAll { $0["files"] == nil } }
      waiting.append(m)
    }
    told?()
  }

  private var given = Set<String>()

  /// Files the share extension left for us. They stay in its box until Dart has taken them in and deletes them,
  /// so an app that is closed halfway finds them again next time.
  func collect() {
    guard let box = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.cheepsoft.PerfectCam")?.appendingPathComponent("arrivals"),
      let all = try? FileManager.default.contentsOfDirectory(at: box, includingPropertiesForKeys: [.creationDateKey])
    else { return }
    // Half copies of a share that was cut off would stay for ever.
    for f in all where f.pathExtension == "part" {
      if let made = try? f.resourceValues(forKeys: [.creationDateKey]).creationDate, made < Date(timeIntervalSinceNow: -86400) { try? FileManager.default.removeItem(at: f) }
    }
    let files = all.filter { $0.pathExtension != "part" && !given.contains($0.path) }.map(\.path)
    guard !files.isEmpty else { return }
    given.formUnion(files)
    put(["what": "files", "files": files, "sent": files.count])
  }

  func open(_ urls: [URL]) {
    if let u = urls.first(where: { $0.scheme == "hien" }) {
      if u.host == "go" { put(["what": u.lastPathComponent]) }
      return
    }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("arrivals")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var files = [String]()
    for u in urls where u.isFileURL {
      let scoped = u.startAccessingSecurityScopedResource()
      defer { if scoped { u.stopAccessingSecurityScopedResource() } }
      let to = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(u.pathExtension)
      if (try? FileManager.default.copyItem(at: u, to: to)) != nil { files.append(to.path) }
      // iOS leaves its own copy in Documents/Inbox and never clears it.
      if u.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: u) }
    }
    if !urls.isEmpty { put(["what": "files", "files": files, "sent": urls.count]) }
  }
}
