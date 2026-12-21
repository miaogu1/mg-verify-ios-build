import Flutter
import UIKit
import Photos

@main
@objc class AppDelegate: FlutterAppDelegate {
  /// 强引用主通道，供 URL 回调（QQ 一键登录 yzwendan://）主动回推 qqLoginResult
  private var saveChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // 注册与 Dart 层同名的方法通道，用 iOS 系统能力实现。
    // messenger 优先用 self（FlutterAppDelegate 遵循 FlutterBinaryMessenger），
    // 避免 didFinishLaunchingWithOptions 时机 window?.rootViewController 为 nil 导致通道注册不上。
    var messenger: FlutterBinaryMessenger? = self as? FlutterBinaryMessenger
    if messenger == nil {
      messenger = (window?.rootViewController as? FlutterViewController)?.binaryMessenger
    }
    if let messenger = messenger {
      let channel = FlutterMethodChannel(name: "cookieweb_save", binaryMessenger: messenger)
      self.saveChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handle(call, result: result)
      }

      // 应用内更新通道：对齐 Android，iOS 不装 APK，返回 MANUAL_OPEN 避免 MissingPluginException
      let updateChannel = FlutterMethodChannel(name: "cookieweb_update", binaryMessenger: messenger)
      updateChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "installApk":
          result("MANUAL_OPEN")
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    // 注：FlutterAppDelegate 已内置遵循 UNUserNotificationCenterDelegate，
    // 无需重复设置 delegate 或再次声明遵循（否则编译报 Redundant conformance）。

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // QQ 一键登录回调：yzwendan://qqlogin?code=xxx&state=xxx
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme == "yzwendan" {
      var code = ""
      var state = ""
      if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
        for item in comps.queryItems ?? [] {
          if item.name == "code" { code = item.value ?? "" }
          if item.name == "state" { state = item.value ?? "" }
        }
      }
      saveChannel?.invokeMethod("qqLoginResult", arguments: ["code": code, "state": state])
      return true
    }
    return super.application(app, open: url, options: options)
  }

  // MARK: - 方法分发
  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "getAppVersion":
      // 检查版本更新需要本机版本号：与 Android MainActivity 的 getAppVersion 对齐
      result(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
    case "getPhotoAccess":
      // 设置页「相册 / 存储权限」：与 Android photoAccess() 返回值对齐
      if #available(iOS 14, *) {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: result("full")
        case .limited: result("selected")
        default: result("denied")
        }
      } else {
        result(PHPhotoLibrary.authorizationStatus() == .authorized ? "full" : "denied")
      }
    case "getPublicDir":
      result(getPublicDir(args["subDir"] as? String))
    case "openFile":
      result(openFile(args["path"] as? String))
    case "shareFile":
      // iOS 应用内下载 IPA 后弹系统分享面板：用户可「存储到文件」或用签名工具打开。
      // iOS 禁止 App 自动安装另一个 App，只能把文件分享出去让用户自行签名安装。
      // 注意：用 if/else 分别 result，不用三元（FlutterResult 不能与 FlutterError 组成三元）。
      shareFile(args["path"] as? String) { ok in
        if ok {
          result("ok")
        } else {
          result(FlutterError(code: "SHARE_FAIL", message: "无法分享文件", details: nil))
        }
      }
    case "saveImage":
      result(saveImage(data: args["data"] as? String, name: args["name"] as? String))
    case "launchScheme":
      result(launchScheme(args["url"] as? String))
    case "launchQQLogin":
      // QQ 一键登录协议（wtloginmqq/mqqapi/mqqopensdkapi）：仅允许这三类协议，
      // 对齐 Android launchQQLogin，Info.plist LSApplicationQueriesSchemes 已声明。
      let urlString = args["url"] as? String ?? ""
      if let url = URL(string: urlString),
         let scheme = url.scheme?.lowercased(),
         ["wtloginmqq", "mqqapi", "mqqopensdkapi"].contains(scheme),
         UIApplication.shared.canOpenURL(url) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        result(true)
      } else {
        result(false)
      }
    case "isAllFilesAccessGranted":
      // iOS 无「所有文件访问」概念，用系统文件选择器即可，直接放行
      result(true)
    case "openAllFilesAccessSettings":
      result(openAppSettings())
    case "isAccessibilityEnabled":
      // iOS 无 Android 无障碍服务机制
      result(false)
    case "openAccessibilitySettings":
      result(openAppSettings())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - 公共目录：iOS 沙盒「文稿/喵咕网络验证/<subDir>」，不存在则创建
  private func getPublicDir(_ subDir: String?) -> String? {
    let safe = (subDir ?? "").filter { $0 != "/" && $0 != "\\" }
    let docs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first
      ?? NSHomeDirectory() + "/Documents"
    let root = (docs as NSString).appendingPathComponent("喵咕网络验证")
    let dir = safe.isEmpty ? root : (root as NSString).appendingPathComponent(safe)
    do {
      try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: nil)
      return dir
    } catch {
      return nil
    }
  }

  // MARK: - 用系统分享面板打开文件（iOS 无「默认应用」概念）
  private func openFile(_ path: String?) -> Bool {
    guard let path = path, FileManager.default.fileExists(atPath: path) else { return false }
    let url = URL(fileURLWithPath: path)
    guard let vc = topViewController() else { return false }
    let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    if let pop = activity.popoverPresentationController {
      pop.sourceView = vc.view
      pop.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1)
    }
    vc.present(activity, animated: true, completion: nil)
    return true
  }

  // MARK: - 弹系统分享面板并回传结果（iOS 应用内下载 IPA 后存文件用）
  private func shareFile(_ path: String?, completion: @escaping (Bool) -> Void) {
    guard let path = path, FileManager.default.fileExists(atPath: path) else {
      completion(false)
      return
    }
    guard let vc = topViewController() else {
      completion(false)
      return
    }
    let url = URL(fileURLWithPath: path)
    let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    if let pop = activity.popoverPresentationController {
      pop.sourceView = vc.view
      pop.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1)
      pop.permittedArrowDirections = []
    }
    activity.completionHandler = { _, completed in completion(completed) }
    vc.present(activity, animated: true, completion: nil)
  }

  // MARK: - 保存二维码图片到相册
  private func saveImage(data: String?, name: String?) -> String {
    guard let b64 = data,
          let raw = Data(base64Encoded: b64),
          let image = UIImage(data: raw) else { return "FAIL" }
    PHPhotoLibrary.requestAuthorization { status in
      guard status == .authorized || status == .limited else { return }
      PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.creationRequestForAsset(from: image)
      } completionHandler: { _, _ in }
    }
    return "OK"
  }

  // MARK: - 拉起外部 App（支付宝/微信/QQ 等自定义 scheme）
  private func launchScheme(_ urlString: String?) -> Bool {
    guard let urlString = urlString, let url = URL(string: urlString) else { return false }
    guard UIApplication.shared.canOpenURL(url) else { return false }
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
    return true
  }

  // MARK: - 打开本 App 系统设置页
  private func openAppSettings() -> Bool {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return false }
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
    return true
  }

  // MARK: - 取当前顶层ViewController（用于弹分享面板）
  private func topViewController() -> UIViewController? {
    var vc: UIViewController?
    if #available(iOS 15.0, *) {
      vc = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }?.rootViewController
    } else {
      vc = UIApplication.shared.keyWindow?.rootViewController
    }
    while let presented = vc?.presentedViewController {
      vc = presented
    }
    return vc
  }
}
