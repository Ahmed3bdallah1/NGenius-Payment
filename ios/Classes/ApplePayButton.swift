import Flutter
import PassKit
import UIKit

final class ApplePayButtonFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    ApplePayButtonPlatformView(
      frame: frame,
      viewId: viewId,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

final class ApplePayButtonPlatformView: NSObject, FlutterPlatformView {
  private let container = UIView()
  private let button = PKPaymentButton(paymentButtonType: .plain, paymentButtonStyle: .black)
  private let channel: FlutterMethodChannel

  init(frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "ngenius_apple_pay_button_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()
    container.frame = frame
    container.backgroundColor = .clear
    button.translatesAutoresizingMaskIntoConstraints = false
    button.cornerRadius = 8
    button.addTarget(self, action: #selector(pressed), for: .touchUpInside)
    container.addSubview(button)
    NSLayoutConstraint.activate([
      button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      button.topAnchor.constraint(equalTo: container.topAnchor),
      button.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
  }

  func view() -> UIView {
    container
  }

  @objc private func pressed() {
    channel.invokeMethod("pressed", arguments: nil)
  }
}
