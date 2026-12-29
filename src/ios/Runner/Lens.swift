import AVFoundation
import Flutter

/// ISO, shutter time and face focus for the camera the plugin already has open.
final class Lens {
  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    guard ["range", "manual", "faces", "aim"].contains(call.method) else { return result(FlutterMethodNotImplemented) }
    guard let id = a["id"] as? String, let d = AVCaptureDevice(uniqueID: id) else { return result(nil) }
    switch call.method {
    case "range":
      guard d.isExposureModeSupported(.custom) else { return result(nil) }
      let f = d.activeFormat
      result([Int(f.minISO.rounded(.up)), Int(f.maxISO), ns(f.minExposureDuration), ns(f.maxExposureDuration)])
    case "manual":
      set(d) { self.expose(d, a["iso"] as? Int, a["ns"] as? Int) }
      result(nil)
    case "aim":
      guard let x = a["x"] as? Double, let y = a["y"] as? Double else { return result(nil) }
      let locked = a["locked"] as? Bool ?? false
      // Given for a phone held upright; the sensor lies turned against that, most by a quarter, and the front one looks in a mirror.
      var turn: CGFloat = 90
      if #available(iOS 27.0, *) { turn = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: nil).videoRotationAngleRelative(toDeviceOrientation: .portrait) }
      var p = CGPoint(x: d.position == .front ? 1 - x : x, y: y)
      for _ in 0..<(Int(turn.rounded()) / 90) { p = CGPoint(x: p.y, y: 1 - p.x) }
      set(d) {
        if a["focus"] as? Bool ?? false, d.isFocusPointOfInterestSupported {
          d.focusPointOfInterest = p
          let mode: AVCaptureDevice.FocusMode = locked ? .autoFocus : .continuousAutoFocus
          if d.isFocusModeSupported(mode) { d.focusMode = mode }
        }
        if a["meter"] as? Bool ?? false, d.isExposurePointOfInterestSupported {
          d.exposurePointOfInterest = p
          let mode: AVCaptureDevice.ExposureMode = locked ? .autoExpose : .continuousAutoExposure
          // Set by hand, the exposure stays as it is.
          if d.exposureMode != .custom, d.isExposureModeSupported(mode) { d.exposureMode = mode }
        }
      }
      result(nil)
    default:
      // The phone finds and follows faces by itself; it only needs to be told whether it may.
      let on = a["on"] as? Bool ?? false
      if #available(iOS 15.4, *) {
        set(d) {
          if d.isFocusModeSupported(.continuousAutoFocus) {
            d.automaticallyAdjustsFaceDrivenAutoFocusEnabled = false
            d.isFaceDrivenAutoFocusEnabled = on
          }
          if d.isExposureModeSupported(.continuousAutoExposure) {
            d.automaticallyAdjustsFaceDrivenAutoExposureEnabled = false
            d.isFaceDrivenAutoExposureEnabled = on
          }
        }
      }
      result(false)
    }
  }

  private func ns(_ t: CMTime) -> Int { Int(CMTimeGetSeconds(t) * 1_000_000_000) }

  private func set(_ d: AVCaptureDevice, _ f: () -> Void) {
    guard (try? d.lockForConfiguration()) != nil else { return }
    f()
    d.unlockForConfiguration()
  }

  private func expose(_ d: AVCaptureDevice, _ iso: Int?, _ time: Int?) {
    guard iso != nil || time != nil, d.isExposureModeSupported(.custom) else {
      if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
      return
    }
    let f = d.activeFormat
    let t = time.map { CMTimeMaximum(f.minExposureDuration, CMTimeMinimum(f.maxExposureDuration, CMTime(value: CMTimeValue($0), timescale: 1_000_000_000))) } ?? AVCaptureDevice.currentExposureDuration
    let i = iso.map { min(f.maxISO, max(f.minISO, Float($0))) } ?? AVCaptureDevice.currentISO
    d.setExposureModeCustom(duration: t, iso: i, completionHandler: nil)
  }
}
