import UIKit
import Flutter

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    dummyMethodToEnforceBundling();
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // UIScene lifecycle (required on iOS 27): plugins register on the scene's implicit engine.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SubnetDeskHinge") {
      HingeStreamHandler.register(with: registrar)
    }
  }

  public func dummyMethodToEnforceBundling() {
      dummy_method_to_enforce_bundling();
    session_get_rgba(nil, 0);
  }
}

/// Streams the fold state of a foldable iPhone (iPhone Duo) to Dart, where the
/// remote session switches to its laptop layout.
///
/// Each event is a map: `available` is false when the device has no hinge.
/// Otherwise `angle` is the hinge angle in degrees (0 closed, 180 flat),
/// `status` is the raw `UIHinge.Status`, and `foldX`/`foldY`/`foldWidth`/
/// `foldHeight` locate the fold line in the Flutter view, in points.
final class HingeStreamHandler: NSObject, FlutterStreamHandler {
  private weak var registrar: FlutterPluginRegistrar?
  private var tracker: UIView?

  private init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterEventChannel(
      name: "com.zibochen.subnetdesk/hinge", binaryMessenger: registrar.messenger())
    channel.setStreamHandler(HingeStreamHandler(registrar: registrar))
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    tracker?.removeFromSuperview()
    tracker = nil
    guard #available(iOS 27.1, *), let hostView = registrar?.viewController?.view else {
      events(["available": false])
      return nil
    }
    let view = HingeTrackerView(frame: hostView.bounds, onChange: events)
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.isUserInteractionEnabled = false
    view.accessibilityElementsHidden = true
    hostView.addSubview(view)
    tracker = view
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    tracker?.removeFromSuperview()
    tracker = nil
    return nil
  }
}

/// An invisible view that fills the Flutter view. It observes the hinge, and
/// lays out again when the window rotates, so the fold line it reports is
/// always in the Flutter view's current coordinates.
@available(iOS 27.1, *)
private final class HingeTrackerView: UIView {
  private let onChange: FlutterEventSink
  private var hinge: UIHinge?
  private var lastSent: NSDictionary?

  init(frame: CGRect, onChange: @escaping FlutterEventSink) {
    self.onChange = onChange
    super.init(frame: frame)
    addInteraction(
      UIHingeInteraction { [weak self] _, update in
        self?.hinge = update.hinge
        self?.publish()
      })
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    publish()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    publish()
  }

  private func publish() {
    let state = currentState() as NSDictionary
    if lastSent?.isEqual(state) == true {
      return
    }
    lastSent = state
    onChange(state)
  }

  private func currentState() -> [String: Any] {
    guard let hinge, let screen = window?.windowScene?.screen else {
      return ["available": false]
    }
    // The fold halves the long side of the inner screen. `bounds` follows the
    // interface orientation, so a tall screen has a horizontal fold.
    let screenBounds = screen.bounds
    let foldInScreen =
      screenBounds.height > screenBounds.width
      ? CGRect(x: screenBounds.minX, y: screenBounds.midY, width: screenBounds.width, height: 0)
      : CGRect(x: screenBounds.midX, y: screenBounds.minY, width: 0, height: screenBounds.height)
    let fold = convert(foldInScreen, from: screen.coordinateSpace)
    return [
      "available": true,
      "status": hinge.status.rawValue,
      "angle": Double(hinge.angle) * 180 / Double.pi,
      "foldX": Double(fold.minX),
      "foldY": Double(fold.minY),
      "foldWidth": Double(fold.width),
      "foldHeight": Double(fold.height),
    ]
  }
}
