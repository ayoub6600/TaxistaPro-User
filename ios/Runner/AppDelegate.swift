import UIKit
import Flutter
import GoogleMaps
import Firebase
import Vision
import WebKit
import webview_flutter_wkwebview
import PushKit
import CallKit
import AVFoundation
import WebRTC
import flutter_callkit_incoming
import ActivityKit

@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate, CallkitIncomingAppDelegate {
  private var voipRegistry: PKPushRegistry?
  /// The incoming call ringing right now (its CallKit id) and the timer asking the server whether
  /// it still rings: a caller who hangs up before an answer must stop the ringing here at once.
  private var ringWatchId: String?
  private var ringWatch: Timer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FirebaseApp.configure()
    GMSServices.provideAPIKey("AIzaSyCLVX-Jnqqo89cZ2xQ6CJflSueG-laba7g")
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "TaxistaCardOcr") {
      CardOcr.register(messenger: registrar.messenger())
    }
    if let registrar = self.registrar(forPlugin: "TaxistaCardFill") {
      CardFillBridge.register(messenger: registrar.messenger(), registry: self)
    }
    if let registrar = self.registrar(forPlugin: "TaxistaCallAudio") {
      CallAudio.register(messenger: registrar.messenger())
      CallTones.register(messenger: registrar.messenger())
    }
    if #available(iOS 10.0, *) {
  UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
}
    application.registerForRemoteNotifications()
    RecurringReminderButtons.register()
    RideOfferButtons.register()
    if let registrar = self.registrar(forPlugin: "TaxistaLiveActivity") {
      RecurringLiveActivities.register(messenger: registrar.messenger())
    }
    RecurringLiveActivities.start()
    // the ride on the lock screen / Dynamic Island: its tokens go to the server natively (background launch)
    if let registrar = self.registrar(forPlugin: "TaxistaRideLiveActivity") {
      RideLiveActivities.register(messenger: registrar.messenger())
    }
    RideLiveActivities.start()
 UIApplication.shared.beginReceivingRemoteControlEvents()

    // Calls (with the driver of the ride, or the administration): PushKit rings the phone through
    // CallKit even when locked; WebRTC's audio starts only once CallKit has activated the session.
    let registry = PKPushRegistry(queue: DispatchQueue.main)
    registry.delegate = self
    registry.desiredPushTypes = [PKPushType.voIP]
    voipRegistry = registry
    #if targetEnvironment(simulator)
    // the Simulator has no CallKit audio session: WebRTC manages the audio itself there
    RTCAudioSession.sharedInstance().useManualAudio = false
    #else
    RTCAudioSession.sharedInstance().useManualAudio = true
    RTCAudioSession.sharedInstance().isAudioEnabled = false
    #endif
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: - PushKit (incoming calls)

  func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
    let token = credentials.token.map { String(format: "%02x", $0) }.joined()
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType, completion: @escaping () -> Void) {
    guard type == .voIP else { completion(); return }
    // iOS requires every VoIP push to be reported to CallKit at once - with a valid UUID, or the
    // plugin reports nothing and iOS kills the app
    let p = payload.dictionaryPayload
    let serverId = ((p["call_id"] as? String) ?? "").lowercased()
    let id = UUID(uuidString: serverId) != nil ? serverId : UUID().uuidString.lowercased()
    let fromDriver = (p["caller_role"] as? String) == "driver"
    let data = flutter_callkit_incoming.Data(id: id, nameCaller: (p["caller_name"] as? String) ?? "إدارة تاكسيستا",
                                             handle: fromDriver ? "سائق · تاكسيستا" : "إدارة تاكسيستا", type: 0)
    data.extra = ["call_id": serverId]
    data.duration = 45000
    // CallKit can refuse the call (an id still registered, the one-call limit...). A VoIP push that
    // ends with no call reported gets the app killed by iOS (SIGKILL 0xBAADCA11, seen on 2026-11-02),
    // so a refused call is replaced by a stand-in that is ended at once. Only a call really on screen
    // tells the server through the signed link in the push, so the caller sees "ringing" only now (no
    // login needed - the app may not even be running); the same link then says whether it still rings.
    let link = (p["alerted_url"] as? String).flatMap(URL.init(string:))
    // PushKit's completion only once the call (or the stand-in) is reported, at most 2 s later
    var finished = false
    let finish = { if !finished { finished = true; completion() } }
    guard let plugin = SwiftFlutterCallkitIncomingPlugin.sharedInstance else {
      reportStandInCall()
      completion()
      return
    }
    plugin.showCallkitIncoming(data, fromPushKit: true, reported: { [weak self] shown in
      if shown, let url = link {
        URLSession.shared.dataTask(with: url).resume()
        self?.watchRinging(id, url)
      } else if !shown {
        self?.reportStandInCall()
      }
      finish()
    })
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { finish() }
  }

  /// Every 2 s while the call rings: once the server says it no longer rings (the caller hung up,
  /// it was answered elsewhere, it timed out) the system call screen goes away - no ghost call.
  private func watchRinging(_ callKitId: String, _ link: URL) {
    stopRingWatch()
    ringWatchId = callKitId
    let until = Date().addingTimeInterval(60)
    ringWatch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      guard let self = self, self.ringWatchId == callKitId else { return }
      if Date() > until { self.stopRingWatch(); return }
      URLSession.shared.dataTask(with: link) { body, _, _ in
        guard let body = body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let status = json["status"] as? String, status != "ringing" else { return }
        DispatchQueue.main.async {
          guard self.ringWatchId == callKitId else { return }
          self.stopRingWatch()
          SwiftFlutterCallkitIncomingPlugin.sharedInstance?.endCall(flutter_callkit_incoming.Data(args: ["id": callKitId]))
        }
      }.resume()
    }
  }

  /// A provider of its own for the stand-in: the plugin's provider is the one that just refused.
  private lazy var standInProvider: CXProvider = {
    let config = CXProviderConfiguration()
    config.supportsVideo = false
    config.maximumCallsPerCallGroup = 1
    config.includesCallsInRecents = false
    return CXProvider(configuration: config)
  }()

  private func reportStandInCall() {
    let uuid = UUID()
    let update = CXCallUpdate()
    update.localizedCallerName = "تاكسيستا"
    standInProvider.reportNewIncomingCall(with: uuid, update: update) { [weak self] _ in
      self?.standInProvider.reportCall(with: uuid, endedAt: Date(), reason: .failed)
    }
  }

  private func stopRingWatch() {
    ringWatch?.invalidate()
    ringWatch = nil
    ringWatchId = nil
  }

  // MARK: - CallKit actions (the Dart side receives the same events and does the work)

  func onAccept(_ call: Call, _ action: CXAnswerCallAction) { stopRingWatch(); action.fulfill() }
  func onDecline(_ call: Call, _ action: CXEndCallAction) { stopRingWatch(); action.fulfill() }
  func onEnd(_ call: Call, _ action: CXEndCallAction) { stopRingWatch(); action.fulfill() }
  func onTimeOut(_ call: Call) { stopRingWatch() }
  func providerDidReset() {}

  func didActivateAudioSession(_ audioSession: AVAudioSession) {
    // the call's category before WebRTC starts: voice chat, hands-free Bluetooth (the car) allowed
    try? audioSession.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP])
    RTCAudioSession.sharedInstance().audioSessionDidActivate(audioSession)
    RTCAudioSession.sharedInstance().isAudioEnabled = true
  }

  func didDeactivateAudioSession(_ audioSession: AVAudioSession) {
    RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
    RTCAudioSession.sharedInstance().isAudioEnabled = false
  }

  // MARK: - Buttons on the evening reminder of a recurring ride (✅ تأكيد / ⏭ تخطي)

  /// A button of the reminder is answered here, natively: the phone may be locked and Flutter not
  /// running. Everything else (a tap on the notification itself, other notifications) goes on to
  /// Firebase / the local notifications plugin as before.
  override func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
    if RecurringReminderButtons.handle(response, completion: completionHandler) { return }
    if RideOfferButtons.handle(response, completion: completionHandler) { return }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }

  /// ⏭ تخطي on the lock-screen card opens the app here (iOS asked Face ID / the code first when locked)
  override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    if RecurringLiveActivities.open(url) { return true }
    if RideLiveActivities.open(url) { return true }
    return super.application(app, open: url, options: options)
  }

  /// the answer shown in place of the question also shows while the app is open
  override func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                       withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    if notification.request.content.userInfo["recurring_result"] != nil {
      completionHandler([.banner, .list])
      return
    }
    super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
  }
}

/// «🚕 مشوارك غدًا!»: the APNs category RECURRING_TOMORROW and its two buttons. The day's token is in
/// the notification; the server checks it and the day's latest state, and its own words replace the
/// question (an answer that did not reach the server keeps the buttons, to press again).
enum RecurringReminderButtons {
  static let category = "RECURRING_TOMORROW"
  static let confirm = "RECURRING_CONFIRM"
  static let skip = "RECURRING_SKIP"

  static func register() {
    // confirm: one tap, even on the lock screen. skip cancels a booked ride: the phone asks Face ID /
    // the code first (on a lock screen), so nobody else holding the phone can skip his day
    // short words with Apple's own action icons (iOS 15+): «تأكيد» / «تخطي», no emoji inside the menu
    let yes: UNNotificationAction
    let no: UNNotificationAction
    if #available(iOS 15.0, *) {
      yes = UNNotificationAction(identifier: confirm, title: "نعم", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "checkmark.circle.fill"))
      no = UNNotificationAction(identifier: skip, title: "ألغِ هذا اليوم", options: [.destructive, .authenticationRequired],
                                icon: UNNotificationActionIcon(systemImageName: "forward.end.fill"))
    } else {
      yes = UNNotificationAction(identifier: confirm, title: "✅ نعم", options: [])
      no = UNNotificationAction(identifier: skip, title: "❌ ألغِ هذا اليوم", options: [.destructive, .authenticationRequired])
    }
    let cat = UNNotificationCategory(identifier: category, actions: [yes, no], intentIdentifiers: [],
                                     hiddenPreviewsBodyPlaceholder: "تذكير بمشوارك", options: [])
    let center = UNUserNotificationCenter.current()
    center.getNotificationCategories { existing in
      var all = existing.filter { $0.identifier != category }
      all.insert(cat)
      center.setNotificationCategories(all)
      // what iOS really holds now (Console / `log stream`): the category id and its two buttons
      center.getNotificationCategories { now in
        for c in now where c.identifier == category {
          NSLog("TaxistaRecurring category=%@ actions=%@", c.identifier, c.actions.map { "\($0.identifier)[\($0.title)] options=\($0.options.rawValue)" }.joined(separator: " | "))
        }
      }
    }
  }

  /// true when the response was one of the two buttons (then completion is called when done)
  static func handle(_ response: UNNotificationResponse, completion: @escaping () -> Void) -> Bool {
    let content = response.notification.request.content
    let action = response.actionIdentifier
    guard content.categoryIdentifier == category, action == confirm || action == skip else { return false }
    let data = fields(content.userInfo)
    guard let id = data["occurrence_id"], !id.isEmpty, let token = data["day_token"], !token.isEmpty else {
      completion()
      return true
    }
    if id == "demo" {
      // the TestFlight tryout: nothing goes to the server
      show(id: id, original: response.notification.request.identifier, data: data,
           title: action == confirm ? "✅ تجربة: زر التأكيد يشتغل" : "⏭ تجربة: زر التخطي يشتغل",
           message: "هذه تجربة فقط؛ ما تسجل شي في حسابك.", retry: false)
      completion()
      return true
    }
    // iOS gives a background moment; ask for a little more so a weak line can still answer
    var task = UIBackgroundTaskIdentifier.invalid
    task = UIApplication.shared.beginBackgroundTask(withName: "recurring-answer") {
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
    let finish = {
      completion()
      if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
    }
    send(id: id, answer: action == confirm ? "attend" : "skip", token: token, seenAt: data["seen_at"] ?? "", attempt: 0) { ok, retry, title, message in
      show(id: id, original: response.notification.request.identifier, data: data, title: title, message: message, retry: retry)
      _ = ok
      finish()
    }
    return true
  }

  /// remote notifications carry the data at the top level; the app's own ones in "payload" (JSON)
  private static func fields(_ info: [AnyHashable: Any]) -> [String: String] {
    var out: [String: String] = [:]
    for (k, v) in info {
      guard let key = k as? String else { continue }
      if let s = v as? String { out[key] = s } else if let n = v as? NSNumber { out[key] = n.stringValue }
    }
    if let p = out["payload"], let d = p.data(using: .utf8), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
      for (k, v) in j { out[k] = "\(v)" }
    }
    return out
  }

  private static var apiBase: String {
    var base = UserDefaults.standard.string(forKey: "flutter.taxista_api_base") ?? "https://taxista.aljidartech.com/"
    if !base.hasSuffix("/") { base += "/" }
    return base
  }

  private static func send(id: String, answer: String, token: String, seenAt: String, attempt: Int,
                           done: @escaping (_ ok: Bool, _ retry: Bool, _ title: String, _ message: String) -> Void) {
    guard let url = URL(string: apiBase + "api/v1/recurring-day/\(id)/\(answer)") else {
      done(false, true, "ما تسجلش ردك", "صار خطأ في التطبيق. افتح «مشاويري المتكررة» ورد من هناك.")
      return
    }
    var req = URLRequest(url: url, timeoutInterval: 15)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    req.httpBody = try? JSONSerialization.data(withJSONObject: ["t": token, "seen_at": seenAt, "platform": "ios"])
    URLSession.shared.dataTask(with: req) { body, resp, error in
      let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
      if let body = body, let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any], let title = j["title"] as? String {
        done((j["success"] as? Bool) == true, false, title, (j["message"] as? String) ?? "")
        return
      }
      if attempt == 0 && (error != nil || status >= 500) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
          send(id: id, answer: answer, token: token, seenAt: seenAt, attempt: 1, done: done)
        }
        return
      }
      done(false, true, "ما تسجلش ردك", error != nil
           ? "ما فيش اتصال بالإنترنت. ردك ما تسجلش؛ اضغط الزر مرة ثانية لما يرجع الاتصال."
           : "ما وصلناش رد واضح من تاكسيستا (\(status)). ردك ما تسجلش؛ جرب مرة ثانية.")
    }.resume()
  }

  /// the server's answer in place of the question; after a failure the buttons stay (same day data)
  private static func show(id: String, original: String, data: [String: String], title: String, message: String, retry: Bool) {
    let center = UNUserNotificationCenter.current()
    let c = UNMutableNotificationContent()
    c.threadIdentifier = "rday-\(id)"
    if retry {
      c.title = data["title"] ?? "🚕 مشوارك غدًا!"
      c.body = "⚠️ " + message + "\n" + (data["message"] ?? "")
      c.categoryIdentifier = category
      var info: [String: String] = ["recurring_result": "retry"]
      for k in ["category", "occurrence_id", "recurring_id", "day_token", "seen_at", "expires_at", "date", "title", "message"] { info[k] = data[k] ?? "" }
      info["category"] = category
      c.userInfo = info
    } else {
      c.title = title
      c.body = message
      c.userInfo = ["recurring_result": "done", "recurring_id": data["recurring_id"] ?? "", "occurrence_id": id]
    }
    center.removeDeliveredNotifications(withIdentifiers: [original])
    center.add(UNNotificationRequest(identifier: "rday-\(id)", content: c, trigger: nil))
  }
}


/// The call's audio when CallKit did not hand over an audio session (its call was refused or ended
/// by the system): WebRTC runs with manual audio on a device, so without this the call connects
/// Where the call's sound goes (owner 2026-11-19: speaker, and the car's Bluetooth): the iPhone's
/// earpiece, its speaker, and every hands-free device iOS offers right now (car, AirPods, headset),
/// named as iOS names them. Choosing one keeps the call's category; only the route changes.
extension CallAudio {
  static func routes() -> [[String: Any]] {
    let s = AVAudioSession.sharedInstance()
    let out = s.currentRoute.outputs.first?.portType
    let inUse = Set(s.currentRoute.inputs.map { $0.uid })
    var list: [[String: Any]] = [
      ["id": "receiver", "name": "سماعة التليفون", "kind": "receiver", "selected": out == .builtInReceiver],
      ["id": "speaker", "name": "مكبر الصوت", "kind": "speaker", "selected": out == .builtInSpeaker],
    ]
    for p in s.availableInputs ?? [] where p.portType != .builtInMic {
      let kind = p.portType == .carAudio ? "car" : (p.portType == .bluetoothHFP ? "bluetooth" : "headset")
      list.append(["id": p.uid, "name": p.portName, "kind": kind, "selected": inUse.contains(p.uid) && out != .builtInSpeaker])
    }
    return list
  }

  static func select(_ id: String) -> Bool {
    let s = AVAudioSession.sharedInstance()
    let rtc = RTCAudioSession.sharedInstance()
    rtc.lockForConfiguration()
    defer { rtc.unlockForConfiguration() }
    do {
      if id == "speaker" {
        try s.overrideOutputAudioPort(.speaker)
      } else {
        try s.overrideOutputAudioPort(.none)
        let want = id == "receiver" ? s.availableInputs?.first(where: { $0.portType == .builtInMic }) : s.availableInputs?.first(where: { $0.uid == id })
        if let port = want { try s.setPreferredInput(port) }
      }
      return true
    } catch {
      return false
    }
  }
}

/// in silence. Dart asks once the call is connected; a session CallKit already activated is kept.
final class CallAudio {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "taxista/call_audio", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "routes" { result(routes()); return }
      if call.method == "select" { result(select((call.arguments as? [String: Any])?["id"] as? String ?? "")); return }
      guard call.method == "ensure" else { result(FlutterMethodNotImplemented); return }
      #if targetEnvironment(simulator)
      result(true)
      #else
      let rtc = RTCAudioSession.sharedInstance()
      if rtc.isAudioEnabled { result(true); return }
      let session = AVAudioSession.sharedInstance()
      do {
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP])
        try session.setActive(true)
        rtc.audioSessionDidActivate(session)
        rtc.isAudioEnabled = true
        result(true)
      } catch {
        result(false)
      }
      #endif
    }
  }
}


/// On-device text recognition for the card scanner (Apple Vision). One path
/// for the live camera ("recognizeFrame") and the photo fallback
/// ("recognizeFile").
///
/// Camera frames arrive as raw BGRA pixels and are read in memory only: no
/// frame is ever written to disk, uploaded or logged here. A photo is only read
/// from the path Dart hands over (Dart deletes it straight afterwards). Only the
/// recognised text lines (with their position) go back to Dart.
final class CardOcr {
  private static let queue = DispatchQueue(label: "taxista.card-ocr", qos: .userInitiated)

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "taxista/card_ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "recognizeFrame":
        guard let data = (args["bytes"] as? FlutterStandardTypedData)?.data,
              let width = args["width"] as? Int, let height = args["height"] as? Int,
              let bytesPerRow = args["bytesPerRow"] as? Int,
              (args["format"] as? String) == "bgra8888",
              data.count >= bytesPerRow * height else {
          result(FlutterError(code: "bad_frame", message: "Unsupported frame", details: nil))
          return
        }
        let rotation = args["rotation"] as? Int ?? 90
        let roi = rect(args["roi"]) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        queue.async {
          let outcome = recognizeFrame(data: data, width: width, height: height, bytesPerRow: bytesPerRow, rotation: rotation, roi: roi)
          DispatchQueue.main.async { result(outcome) }
        }
      case "recognizeFile":
        guard let path = args["path"] as? String else {
          result(FlutterError(code: "bad_file", message: "No file", details: nil))
          return
        }
        queue.async {
          let outcome = recognizeFile(path: path)
          DispatchQueue.main.async { result(outcome) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func rect(_ raw: Any?) -> CGRect? {
    guard let list = raw as? [NSNumber], list.count == 4 else { return nil }
    let r = CGRect(x: list[0].doubleValue, y: list[1].doubleValue, width: list[2].doubleValue, height: list[3].doubleValue)
    return r.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
  }

  private static func orientation(_ degrees: Int) -> CGImagePropertyOrientation {
    switch (degrees % 360 + 360) % 360 {
    case 90: return .right
    case 180: return .down
    case 270: return .left
    default: return .up
    }
  }

  private static func request(roi: CGRect?) -> VNRecognizeTextRequest {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Digits and names must be read as printed, never "corrected" into words.
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    request.minimumTextHeight = 0.02
    if let roi = roi {
      // Vision's region is normalised to the upright image with a lower-left origin.
      let widened = roi.insetBy(dx: -roi.width * 0.05, dy: -roi.height * 0.08).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
      request.regionOfInterest = CGRect(x: widened.minX, y: 1 - widened.maxY, width: widened.width, height: widened.height)
    }
    return request
  }

  /// Lines in the upright image, top-left origin, normalised to the WHOLE image.
  private static func lines(_ request: VNRecognizeTextRequest) -> [[String: Any]] {
    let roi = request.regionOfInterest
    return (request.results ?? []).compactMap { observation -> [String: Any]? in
      let candidates = observation.topCandidates(3)
      guard let best = candidates.first else { return nil }
      // Results are relative to the region of interest: map them back to the image.
      let b = observation.boundingBox
      let x = roi.minX + b.minX * roi.width
      let y = roi.minY + b.minY * roi.height
      let w = b.width * roi.width
      let h = b.height * roi.height
      return [
        "text": best.string,
        "conf": Double(best.confidence),
        "alts": candidates.dropFirst().map { $0.string },
        "box": [Double(x), Double(1 - y - h), Double(w), Double(h)],
      ]
    }
  }

  private static func recognizeFrame(data: Foundation.Data, width: Int, height: Int, bytesPerRow: Int, rotation: Int, roi: CGRect) -> [String: Any] {
    var mutable = data
    return mutable.withUnsafeMutableBytes { raw -> [String: Any] in
      guard let base = raw.baseAddress else { return ["lines": []] }
      var buffer: CVPixelBuffer?
      let status = CVPixelBufferCreateWithBytes(nil, width, height, kCVPixelFormatType_32BGRA, base, bytesPerRow, nil, nil, nil, &buffer)
      guard status == kCVReturnSuccess, let pixels = buffer else { return ["lines": []] }
      let luma = averageLuma(base: base.assumingMemoryBound(to: UInt8.self), width: width, height: height, bytesPerRow: bytesPerRow, rotation: rotation, roi: roi)
      let req = request(roi: roi)
      let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation(rotation), options: [:])
      do {
        try handler.perform([req])
      } catch {
        return ["lines": [], "luma": luma]
      }
      return ["lines": lines(req), "luma": luma]
    }
  }

  /// Brightness of the card area (sampled), so the screen can suggest the torch.
  private static func averageLuma(base: UnsafeMutablePointer<UInt8>, width: Int, height: Int, bytesPerRow: Int, rotation: Int, roi: CGRect) -> Double {
    var total = 0.0
    var count = 0.0
    for i in 0..<16 {
      for j in 0..<10 {
        let ux = roi.minX + roi.width * (Double(i) + 0.5) / 16
        let uy = roi.minY + roi.height * (Double(j) + 0.5) / 10
        // Upright point -> buffer point.
        let bx: Double
        let by: Double
        switch (rotation % 360 + 360) % 360 {
        case 90: bx = uy; by = 1 - ux
        case 180: bx = 1 - ux; by = 1 - uy
        case 270: bx = 1 - uy; by = ux
        default: bx = ux; by = uy
        }
        let px = min(width - 1, max(0, Int(bx * Double(width))))
        let py = min(height - 1, max(0, Int(by * Double(height))))
        let p = base + py * bytesPerRow + px * 4
        total += 0.114 * Double(p[0]) + 0.587 * Double(p[1]) + 0.299 * Double(p[2])
        count += 1
      }
    }
    return count > 0 ? total / count : 0
  }

  private static func recognizeFile(path: String) -> [String: Any] {
    guard let image = UIImage(contentsOfFile: path), let cg = image.cgImage else { return ["lines": []] }
    let req = request(roi: nil)
    let handler = VNImageRequestHandler(cgImage: cg, orientation: fileOrientation(image.imageOrientation), options: [:])
    do {
      try handler.perform([req])
    } catch {
      return ["lines": []]
    }
    return ["lines": lines(req)]
  }

  private static func fileOrientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
    switch o {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }
}

/// Smart Fill: puts one saved card into the bank's payment form in one tap.
///
/// The bank's card form lives in a cross-origin iframe, so the page around it
/// can never reach it. This host can: it installs a script into EVERY frame of
/// the payment web view (`forMainFrameOnly: false`, in an isolated content
/// world the page's own JavaScript cannot see); the script does nothing unless
/// the frame's own origin is on the exact allow-list and its own document has
/// the card-form fingerprint. Native code then delivers the card only to that
/// verified frame, only after the customer's tap, as call arguments (never in
/// a URL, storage, log or global), and forgets it. The CVV never enters here.
final class CardFillBridge: NSObject {
  static let shared = CardFillBridge()

  private var channel: FlutterMethodChannel?
  private weak var registry: FlutterPluginRegistry?
  private var sessions: [Int64: Session] = [:]

  private struct Origin: Equatable {
    let scheme: String, host: String, port: Int
    init?(_ raw: String) {
      guard let url = URL(string: raw), let scheme = url.scheme, let host = url.host else { return nil }
      self.scheme = scheme; self.host = host; self.port = url.port ?? (scheme == "https" ? 443 : 80)
    }
    init(_ origin: WKSecurityOrigin) {
      scheme = origin.protocol; host = origin.host
      port = origin.port != 0 ? origin.port : (origin.protocol == "https" ? 443 : 80)
    }
  }

  private final class Session: NSObject, WKScriptMessageHandler {
    let id: Int64
    let origins: [Origin]
    weak var owner: CardFillBridge?
    weak var webView: WKWebView?
    var ready: WKFrameInfo?

    init(id: Int64, origins: [Origin], owner: CardFillBridge) {
      self.id = id; self.origins = origins; self.owner = owner
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
      guard let body = message.body as? [String: Any], let kind = body["t"] as? String else { return }
      // Native re-checks who is talking: only an approved origin's frame counts.
      guard origins.contains(Origin(message.frameInfo.securityOrigin)) else { return }
      switch kind {
      case "ready": ready = message.frameInfo; owner?.emit(id, "ready")
      case "gone": ready = nil; owner?.emit(id, "gone")
      default: break
      }
    }
  }

  @available(iOS 14.0, *)
  private static let world = WKContentWorld.world(name: "taxista-card-fill")

  static func register(messenger: FlutterBinaryMessenger, registry: FlutterPluginRegistry) {
    let bridge = CardFillBridge.shared
    bridge.registry = registry
    let channel = FlutterMethodChannel(name: "taxista/card_fill", binaryMessenger: messenger)
    bridge.channel = channel
    channel.setMethodCallHandler { call, result in bridge.handle(call, result) }
  }

  private func emit(_ id: Int64, _ state: String) {
    DispatchQueue.main.async { self.channel?.invokeMethod("state", arguments: ["webViewId": Int(id), "state": state]) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard #available(iOS 14.0, *), let args = call.arguments as? [String: Any],
          let id = (args["webViewId"] as? NSNumber)?.int64Value else {
      result(call.method == "dispose" ? nil : (call.method == "install" ? false : ["ok": false, "reason": "unsupported"]))
      return
    }
    switch call.method {
    case "install": result(install(id, args))
    case "fill": fill(id, args, result)
    case "dispose": dispose(id); result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  @available(iOS 14.0, *)
  private func install(_ id: Int64, _ args: [String: Any]) -> Bool {
    guard let script = args["script"] as? String, let raw = args["origins"] as? [String], !raw.isEmpty,
          let registry = registry,
          let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(forIdentifier: id, withPluginRegistry: registry) else { return false }
    let origins = raw.compactMap(Origin.init)
    guard origins.count == raw.count else { return false }
    dispose(id)
    let session = Session(id: id, origins: origins, owner: self)
    session.webView = webView
    let controller = webView.configuration.userContentController
    controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: CardFillBridge.world))
    controller.add(session, contentWorld: CardFillBridge.world, name: "taxistaFill")
    sessions[id] = session
    return true
  }

  @available(iOS 14.0, *)
  private func fill(_ id: Int64, _ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let session = sessions[id], let webView = session.webView, let frame = session.ready,
          session.origins.contains(Origin(frame.securityOrigin)) else {
      result(["ok": false, "reason": "no_ready_frame"])
      return
    }
    var values: [String: Any] = [
      "pan": args["pan"] as? String ?? "", "exp": args["exp"] as? String ?? "",
      "name": args["name"] as? String ?? "", "terms": (args["terms"] as? Bool) ?? false,
    ]
    webView.callAsyncJavaScript("return window.__tfFill(pan, exp, name, terms);", arguments: values, in: frame, in: CardFillBridge.world) { outcome in
      values.removeAll()  // drop our copy of the card
      switch outcome {
      case .success(let value):
        // Hand back labels only, whatever the page context returned.
        let map = value as? [String: Any] ?? [:]
        var clean: [String: Any] = ["ok": (map["ok"] as? Bool) ?? false]
        for key in ["pan", "exp", "name", "terms", "reason"] { if let text = map[key] as? String { clean[key] = text } }
        result(clean)
      case .failure:
        result(["ok": false, "reason": "no_ready_frame"])
      }
    }
  }

  private func dispose(_ id: Int64) {
    guard let session = sessions.removeValue(forKey: id) else { return }
    if #available(iOS 14.0, *), let webView = session.webView {
      webView.configuration.userContentController.removeScriptMessageHandler(forName: "taxistaFill", contentWorld: CardFillBridge.world)
    }
  }
}


/// What the caller hears, built in memory (no sound files): the European telephone tones at
/// 425 Hz used in Libya and Egypt - "connecting" (a short pip every 2 s), "ringback" (1 s on,
/// 4 s off, once the other phone really rings), "busy" (declined / no answer), "ended" (the other
/// side hung up: three falling tones) and "failed" (the network dropped the call). They play in the
/// call's own audio session: an active session is used as it is, never reconfigured or ended.
final class CallTones {
  private static var player: AVAudioPlayer?

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "taxista/call_tones", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "play":
        let tone = (call.arguments as? [String: Any])?["tone"] as? String ?? ""
        play(tone)
        result(nil)
      case "stop":
        stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// (frequencies in Hz, seconds) segments; 0 Hz is silence.
  private static func segments(_ tone: String) -> (parts: [([Double], Double)], loops: Int)? {
    switch tone {
    case "connecting": return ([([425], 0.25), ([0], 1.75)], -1)
    case "ringback": return ([([425], 1.0), ([0], 4.0)], -1)
    case "busy": return ([([425], 0.5), ([0], 0.5), ([425], 0.5), ([0], 0.5), ([425], 0.5), ([0], 0.5)], 0)
    case "ended": return ([([880], 0.18), ([0], 0.07), ([660], 0.18), ([0], 0.07), ([440], 0.3)], 0)
    case "failed": return ([([950], 0.3), ([1400], 0.3), ([1800], 0.3)], 0)
    default: return nil
    }
  }

  private static func wav(_ parts: [([Double], Double)]) -> Foundation.Data {
    let rate = 16000.0
    var samples = [Int16]()
    for (freqs, seconds) in parts {
      let count = Int(seconds * rate)
      let fade = min(160, count / 4)
      for i in 0..<count {
        var v = 0.0
        if freqs.first != 0 {
          for f in freqs { v += sin(2 * Double.pi * f * Double(i) / rate) }
          v /= Double(freqs.count)
          let edge = min(i, count - 1 - i)
          if edge < fade { v *= Double(edge) / Double(fade) } // no clicks
        }
        samples.append(Int16(v * 0.35 * Double(Int16.max)))
      }
    }
    var data = Foundation.Data()
    func u32(_ x: UInt32) { var y = x.littleEndian; data.append(Foundation.Data(bytes: &y, count: 4)) }
    func u16(_ x: UInt16) { var y = x.littleEndian; data.append(Foundation.Data(bytes: &y, count: 2)) }
    let bytes = UInt32(samples.count * 2)
    data.append("RIFF".data(using: .ascii)!); u32(36 + bytes); data.append("WAVE".data(using: .ascii)!)
    data.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
    data.append("data".data(using: .ascii)!); u32(bytes)
    samples.withUnsafeBufferPointer { data.append(Foundation.Data(buffer: $0)) }
    return data
  }

  private static func play(_ tone: String) {
    stop()
    guard let spec = segments(tone) else { return }
    let session = AVAudioSession.sharedInstance()
    if session.category != .playAndRecord {
      // before CallKit / WebRTC set the call up (the simulator, a call that never reached CallKit)
      try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP])
    }
    guard let p = try? AVAudioPlayer(data: wav(spec.parts)) else { return }
    p.numberOfLoops = spec.loops
    p.volume = 0.8
    p.prepareToPlay()
    p.play()
    player = p
  }

  private static func stop() {
    player?.stop()
    player = nil
  }
}


