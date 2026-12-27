import Flutter
import UIKit
import WebKit
import WidgetKit
import LinkPresentation
import Photos
import ImageIO
import StoreKit

/// Native half of the MV2 ↔ iOS integration.
///
/// Two jobs, both on one channel (`mv2/native`):
///
/// * **Home Screen quick actions** — the static items in `Info.plist` carry a
///   `route` in their `userInfo`; tapping one hands that route to Dart, which
///   navigates with go_router. A cold-launch tap arrives before Dart is
///   listening, so it is buffered until `consumePendingQuickAction` asks for it.
/// * **Widget snapshot** — Dart posts a small JSON document which is written to
///   the shared App Group container; the `MV2Widget` extension only reads it.
///   The extension never talks to the network or sees cookies.
///
/// Keep the App Group id in sync with `MV2Widget/MV2Widget.entitlements` and
/// `lib/core/native/mv2_native_bridge.dart`.
final class MV2NativeBridge {
  static let shared = MV2NativeBridge()

  static let appGroupId = "group.tech.zb.v2ex.maui.app"
  static let snapshotKey = "mv2.widget.snapshot"
  private static let channelName = "mv2/native"

  private var channel: FlutterMethodChannel?

  /// A shortcut tapped before Dart registered its handler (cold start).
  private var pendingQuickAction: String?

  private init() {}

  func configure(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = channel
  }

  /// Entry point for both `willConnectTo` (cold) and `performActionFor` (warm).
  func handleQuickAction(route: String?) {
    guard let route, !route.isEmpty else { return }
    pendingQuickAction = route
    channel?.invokeMethod("quickAction", arguments: ["route": route])
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "feedbackDevice":
      // Use the hardware model, never the user's editable device name.
      #if targetEnvironment(simulator)
      let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? UIDevice.current.model
      #else
      var info = utsname()
      uname(&info)
      let model = withUnsafeBytes(of: &info.machine) { bytes in
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
      }
      #endif
      let device = UIDevice.current
      result(["system": "\(device.systemName) \(device.systemVersion)", "model": model])

    case "proPurchaseProof":
      if #available(iOS 15.0, *) {
        Task { @MainActor in
          for await verification in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = verification,
               transaction.productID == "mv2.pro.lifetime",
               transaction.revocationDate == nil {
              result(verification.jwsRepresentation)
              return
            }
          }
          result(nil)
        }
      } else {
        result(nil)
      }

    case "shareApp":
      presentAppShare(call.arguments, result: result)

    case "setWidgetSnapshot":
      guard let payload = call.arguments as? [String: Any] else {
        result(
          FlutterError(
            code: "bad-arguments",
            message: "setWidgetSnapshot expects a map",
            details: nil
          )
        )
        return
      }
      writeSnapshot(payload)
      reloadWidgets()
      result(nil)

    case "reloadWidgets":
      reloadWidgets()
      result(nil)

    case "consumePendingQuickAction":
      let route = pendingQuickAction
      pendingQuickAction = nil
      result(route)

    case "horizontalSizeClass":
      // Apple 折叠屏适配：普通 iPhone（含横屏）恒为 compact；iPhone Duo
      // 展开内屏为 regular。这是 UIKit trait 而非宽度断点——Duo 展开 871pt
      // 与 iPhone 横屏 874pt 几乎同宽，裸宽度无法区分，靠 size class 才能
      // 让 Duo 展开进入双栏而不误伤手机横屏（Dart: mv2_breakpoints.dart）。
      result(Self.currentHorizontalSizeClass)

    case "uiGeometry":
      // Duo 的尾侧竖带里，系统自己会画一列状态栏（灵动岛 + 时钟/信号/电量）。
      // 这条竖带在 Duo 折叠（外屏）和展开（内屏）时都存在，Dart 侧要据此
      // 把 shell chrome 放进竖带、并让开系统那一列 —— 只有 UIKit 知道那列
      // 占多高，所以把 statusBarFrame 一并报给 Dart（Dart: scene_geometry.dart）。
      result(Self.currentUiGeometry)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func presentAppShare(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let args = arguments as? [String: Any],
      let text = args["text"] as? String,
      let title = args["title"] as? String,
      let urlString = args["url"] as? String,
      let url = URL(string: urlString),
      let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive }),
      let window = scene.windows.first(where: { $0.isKeyWindow }),
      var presenter = window.rootViewController
    else {
      result(FlutterError(code: "share_unavailable", message: "Cannot present sharing", details: nil))
      return
    }
    while let presented = presenter.presentedViewController {
      presenter = presented
    }
    guard !(presenter is UIActivityViewController) else {
      result(FlutterError(code: "share_busy", message: "Sharing is already open", details: nil))
      return
    }

    let item = MV2AppShareItem(text: text, title: title, url: url)
    let controller = UIActivityViewController(activityItems: [item], applicationActivities: nil)
    if let popover = controller.popoverPresentationController {
      popover.sourceView = presenter.view
      if let rect = args["sourceRect"] as? [String: Double],
        let x = rect["x"], let y = rect["y"],
        let width = rect["width"], let height = rect["height"] {
        let source = presenter.view.convert(CGRect(x: x, y: y, width: width, height: height), from: window)
        let clipped = source.intersection(presenter.view.bounds)
        popover.sourceRect = clipped.isNull ? CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1) : clipped
      } else {
        popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
      }
    }
    controller.completionWithItemsHandler = { _, _, _, error in
      if let error {
        result(FlutterError(code: "share_failed", message: error.localizedDescription, details: nil))
      } else {
        result(nil)
      }
    }
    presenter.present(controller, animated: true)
  }

  /// `UIWindowScene.traitCollection.horizontalSizeClass` 归一化字符串:
  /// "compact" / "regular" / "unspecified"。
  static var currentHorizontalSizeClass: String {
    guard
      let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first,
      let window = scene.windows.first(where: { $0.isKeyWindow })
    else { return "unspecified" }
    switch window.traitCollection.horizontalSizeClass {
    case .regular: return "regular"
    case .compact: return "compact"
    default: return "unspecified"
    }
  }

  /// `{"statusBar": {x,y,width,height}, "safeArea": {top,left,bottom,right}}`
  /// for the key window's scene, in logical points.
  ///
  /// `statusBarFrame` is the key piece: on the Duo the status bar is a vertical
  /// column inside the trailing sensor-bar strip, so its `bottom` tells Dart how
  /// far down the system chrome reaches — the rail must start below it.
  static var currentUiGeometry: [String: Any] {
    guard
      let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first,
      let window = scene.windows.first(where: { $0.isKeyWindow })
    else { return [:] }
    let status = scene.statusBarManager?.statusBarFrame ?? .zero
    let insets = window.safeAreaInsets
    return [
      "statusBar": [
        "x": status.origin.x,
        "y": status.origin.y,
        "width": status.size.width,
        "height": status.size.height,
      ],
      "safeArea": [
        "top": insets.top,
        "left": insets.left,
        "bottom": insets.bottom,
        "right": insets.right,
      ],
    ]
  }

  private func writeSnapshot(_ payload: [String: Any]) {
    guard
      let defaults = UserDefaults(suiteName: Self.appGroupId),
      let data = try? JSONSerialization.data(withJSONObject: payload)
    else { return }
    defaults.set(data, forKey: Self.snapshotKey)
  }

  private func reloadWidgets() {
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
  }
}

/// The preview icon is metadata, not an image attachment. Recipients still
/// receive the invitation text and store URL, without an extra logo file.
private final class MV2AppShareItem: NSObject, UIActivityItemSource {
  let text: String
  let title: String
  let url: URL

  init(text: String, title: String, url: URL) {
    self.text = text
    self.title = title
    self.url = url
  }

  func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
    text
  }

  func activityViewController(_ activityViewController: UIActivityViewController,
    itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
    text
  }

  func activityViewController(_ activityViewController: UIActivityViewController,
    subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
    title
  }

  func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
    let metadata = LPLinkMetadata()
    metadata.title = title
    metadata.url = url
    metadata.originalURL = url
    if let image = UIImage(named: "ShareAppIcon") {
      metadata.iconProvider = NSItemProvider(object: image)
      metadata.imageProvider = NSItemProvider(object: image)
    }
    return metadata
  }
}

final class MV2MediaBridge {
  static let shared = MV2MediaBridge()
  private var channel: FlutterMethodChannel?

  func configure(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "mv2/media", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "saveImage" else { result(FlutterMethodNotImplemented); return }
      guard let args = call.arguments as? [String: Any],
        let path = args["path"] as? String,
        let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
        let type = CGImageSourceGetType(source)
      else { result(FlutterError(code: "invalid_image", message: "Invalid image file", details: nil)); return }

      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
          DispatchQueue.main.async {
            result(FlutterError(code: "photo_permission_denied", message: "Photo access denied", details: nil))
          }
          return
        }
        PHPhotoLibrary.shared().performChanges({
          let request = PHAssetCreationRequest.forAsset()
          let options = PHAssetResourceCreationOptions()
          options.uniformTypeIdentifier = type as String
          request.addResource(with: .photo, fileURL: URL(fileURLWithPath: path), options: options)
        }) { success, error in
          DispatchQueue.main.async {
            if success { result(nil) }
            else { result(FlutterError(code: "save_failed", message: error?.localizedDescription ?? "Save failed", details: nil)) }
          }
        }
      }
    }
    self.channel = channel
  }
}

/// Native half of the `mv2/web_cookies` channel (Dart:
/// `lib/core/network/web_cookie_bridge.dart`).
///
/// Lives in this file rather than its own because the Runner target uses a
/// classic pbxproj file list — a new .swift file would need project surgery.
///
/// Google OAuth finishes inside the in-app WKWebView, where the session cookie
/// (`PB3_SESSION`) is HttpOnly and therefore invisible to JavaScript. Dart
/// asks this bridge for the raw Cookie header straight from the shared
/// `WKWebsiteDataStore` — the same store `webview_flutter` writes to — and
/// seeds it into the Dio cookie jar.
final class WebCookieBridge {
  static let shared = WebCookieBridge()
  private static let channelName = "mv2/web_cookies"

  private init() {}

  func configure(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getCookies":
        guard
          let arguments = call.arguments as? [String: Any],
          let target = arguments["url"] as? String,
          let url = URL(string: target),
          let host = url.host
        else {
          result(
            FlutterError(
              code: "bad-arguments",
              message: "getCookies expects {url}",
              details: nil
            )
          )
          return
        }
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
          // Same filter Android's CookieManager.getCookie applies: only the
          // cookies the target host would send (v2ex.com, incl. subdomains).
          let header = cookies
            .filter { cookie in
              cookie.domain.hasSuffix(host) || host.hasSuffix(cookie.domain)
            }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
          result(header)
        }

      case "clearCookies":
        // 登录前清掉 v2ex.com 的旧会话，保证 OAuth 起点干净（Android 侧因
        // CookieManager 没有按域 API 是整 jar 清空；iOS 可以精确过滤）。
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
          let stale = cookies.filter { $0.domain.contains("v2ex.com") }
          guard !stale.isEmpty else {
            result(nil)
            return
          }
          let group = DispatchGroup()
          DispatchQueue.main.async {
            for cookie in stale {
              group.enter()
              store.delete(cookie) { group.leave() }
            }
            group.notify(queue: .main) { result(nil) }
          }
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Native half of the `mv2/clipboard` channel (Dart:
/// `lib/core/deeplink/clipboard_probe.dart`).
///
/// iOS 16+ 会给每次代码读取剪贴板弹「允许粘贴」确认。这个探针暴露两个
/// Apple 提供的**无提示**检测接口：`changeCount` 与 `detectPatterns` ——
/// 读它们不会触发确认，Dart 只有在「剪贴板变化过且疑似网页链接」时才
/// 真正读内容，让系统确认只在真的有新链接可打开时出现一次。
final class ClipboardProbeBridge {
  static let shared = ClipboardProbeBridge()
  private static let channelName = "mv2/clipboard"

  private init() {}

  func configure(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "changeCount":
        // 读计数不触发粘贴确认。
        result(Int(UIPasteboard.general.changeCount))

      case "hasProbableWebURL":
        if #available(iOS 16.0, *) {
          UIPasteboard.general.detectPatterns(
            for: [.probableWebURL]
          ) { outcome in
            switch outcome {
            case .success(let patterns):
              result(patterns.contains(.probableWebURL))
            case .failure:
              // 检测失败按「可能是链接」处理：回退到真正读取的旧行为。
              result(true)
            }
          }
        } else {
          result(true)
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
