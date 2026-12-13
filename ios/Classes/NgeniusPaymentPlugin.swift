import Flutter
import PassKit
import UIKit
import NISdk

public class NgeniusPaymentPlugin: NSObject, FlutterPlugin, CardPaymentDelegate {
  private var pendingResult: FlutterResult?
  private var applePayResult: FlutterResult?
  private var applePayViewController: PKPaymentAuthorizationViewController?
  private var authorizedPaymentData: [String: Any]?
  private var applePayFailure: FlutterError?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ngenius_payment",
      binaryMessenger: registrar.messenger()
    )
    let instance = NgeniusPaymentPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.register(
      ApplePayButtonFactory(messenger: registrar.messenger()),
      withId: "ngenius_apple_pay_button"
    )
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getPlatformVersion":
      result("iOS " + UIDevice.current.systemVersion)
    case "launchCardPayment":
      launchCardPayment(call: call, result: result)
    case "isApplePayAvailable":
      result(PKPaymentAuthorizationController.canMakePayments())
    case "authorizeApplePay":
      authorizeApplePay(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func authorizeApplePay(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard applePayResult == nil else {
      result(
        FlutterError(
          code: "IN_PROGRESS",
          message: "Apple Pay is already in progress",
          details: nil
        )
      )
      return
    }

    guard
      let args = call.arguments as? [String: Any],
      let merchantId = args["merchantId"] as? String,
      !merchantId.isEmpty
    else {
      result(
        FlutterError(
          code: "NO_MERCHANT",
          message: "Apple Pay merchant ID is missing",
          details: nil
        )
      )
      return
    }

    let request = PKPaymentRequest()
    request.merchantIdentifier = merchantId
    request.countryCode = "SA"
    request.currencyCode = nonEmpty(args["currencyCode"] as? String) ?? "SAR"
    request.merchantCapabilities = [.capability3DS, .capabilityCredit, .capabilityDebit]
    request.supportedNetworks = [.visa, .masterCard, .mada]
    NSLog("Apple Pay merchant=%@", merchantId)

    let amountText = args["amount"] as? String ?? "0"
    let amount = NSDecimalNumber(string: amountText)
    guard amount != NSDecimalNumber.notANumber else {
      result(
        FlutterError(
          code: "INVALID_AMOUNT",
          message: "Apple Pay amount is invalid",
          details: nil
        )
      )
      return
    }

    let label = nonEmpty(args["label"] as? String) ?? "Magic Clean"
    if label == "Magic Clean" {
      request.paymentSummaryItems = [
        PKPaymentSummaryItem(label: "Magic Clean", amount: amount),
      ]
    } else {
      request.paymentSummaryItems = [
        PKPaymentSummaryItem(label: label, amount: amount),
        PKPaymentSummaryItem(label: "Magic Clean", amount: amount),
      ]
    }

    guard let controller = PKPaymentAuthorizationViewController(paymentRequest: request) else {
      result(
        FlutterError(
          code: "APPLE_PAY_UNAVAILABLE",
          message: "Apple Pay is not enabled for this app. Add merchant.app.magic.clean to App ID app.magic.clean.mg and reinstall.",
          details: nil
        )
      )
      return
    }
    guard let root = topViewController() else {
      result(
        FlutterError(
          code: "NO_ACTIVITY",
          message: "No UIViewController available",
          details: nil
        )
      )
      return
    }

    applePayResult = result
    authorizedPaymentData = nil
    applePayFailure = nil
    applePayViewController = controller
    controller.delegate = self
    root.present(controller, animated: true)
  }

  private func completeApplePay(_ value: Any) {
    let callback = applePayResult
    applePayResult = nil
    authorizedPaymentData = nil
    applePayFailure = nil
    applePayViewController = nil
    callback?(value)
  }

  private func nonEmpty(_ value: String?) -> String? {
    guard let value = value, !value.isEmpty else { return nil }
    return value
  }

  private func launchCardPayment(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard pendingResult == nil else {
      result(
        FlutterError(
          code: "IN_PROGRESS",
          message: "A payment is already in progress",
          details: nil
        )
      )
      return
    }

    guard
      let args = call.arguments as? [String: Any],
      let orderJson = args["orderJson"] as? String,
      let data = orderJson.data(using: .utf8)
    else {
      result(
        FlutterError(
          code: "INVALID_ARGS",
          message: "orderJson is required on iOS",
          details: nil
        )
      )
      return
    }

    guard let root = topViewController() else {
      result(
        FlutterError(
          code: "NO_ACTIVITY",
          message: "No UIViewController available",
          details: nil
        )
      )
      return
    }

    do {
      let orderResponse = try JSONDecoder().decode(OrderResponse.self, from: data)
      pendingResult = result
      NISdk.sharedInstance.showCardPaymentViewWith(
        cardPaymentDelegate: self,
        overParent: root,
        for: orderResponse
      )
    } catch {
      result(
        FlutterError(
          code: "ORDER_DECODE_FAILED",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  public func paymentDidComplete(with status: PaymentStatus) {
    let mapped: String
    switch status {
    case .PaymentSuccess:
      mapped = "success"
    case .PartiallyAuthorised:
      mapped = "partially_authorised"
    case .PaymentPostAuthReview:
      mapped = "post_auth_review"
    case .PaymentFailed, .PartialAuthDeclined, .PartialAuthDeclineFailed, .InValidRequest:
      mapped = "failed"
    case .PaymentCancelled:
      mapped = "cancelled"
    @unknown default:
      mapped = "unknown"
    }

    pendingResult?([
      "status": mapped,
      "paidAt": ISO8601DateFormatter().string(from: Date()),
      "message": mapped,
    ] as [String: Any])
    pendingResult = nil
  }

  public func authorizationDidComplete(with status: AuthorizationStatus) {
    if status == .AuthFailed {
      pendingResult?([
        "status": "failed",
        "message": "Authorization failed",
      ] as [String: Any])
      pendingResult = nil
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window =
      scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
      ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}

extension NgeniusPaymentPlugin: PKPaymentAuthorizationViewControllerDelegate {
  public func paymentAuthorizationViewController(
    _ controller: PKPaymentAuthorizationViewController,
    didAuthorizePayment payment: PKPayment,
    handler completion: @escaping (PKPaymentAuthorizationResult) -> Void
  ) {
    do {
      let object = try JSONSerialization.jsonObject(with: payment.token.paymentData)
      guard let data = object as? [String: Any] else {
        throw NSError(domain: "ngenius_payment", code: 1)
      }
      authorizedPaymentData = data
      completion(PKPaymentAuthorizationResult(status: .success, errors: nil))
    } catch {
      applePayFailure = FlutterError(
        code: "INVALID_TOKEN",
        message: "Apple Pay token could not be read",
        details: nil
      )
      completion(PKPaymentAuthorizationResult(status: .failure, errors: nil))
    }
  }

  public func paymentAuthorizationViewControllerDidFinish(
    _ controller: PKPaymentAuthorizationViewController
  ) {
    let payload = authorizedPaymentData
    let failure = applePayFailure
    controller.dismiss(animated: true) {
      if let failure = failure {
        self.completeApplePay(failure)
      } else if let payload = payload {
        self.completeApplePay(["paymentData": payload])
      } else {
        self.completeApplePay(["cancelled": true])
      }
    }
  }
}
