#if canImport(UIKit)
import UIKit
import Flutter
import UserNotifications
import StoreKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var notificationChannel: FlutterMethodChannel?
  private var trialChannel: FlutterMethodChannel?
  
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    
    // Set UNUserNotificationCenter delegate for handling notifications
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self

      // Request authorization for notifications
      requestNotificationPermissions()
    }
    
    GeneratedPluginRegistrant.register(with: self)
    
    // Set up method channel for APNS token communication
    if let controller = window?.rootViewController as? FlutterViewController {
      configureTrialChannel(controller.binaryMessenger)
      notificationChannel = FlutterMethodChannel(
        name: "com.dhdsoftware.cashsense/notifications",
        binaryMessenger: controller.binaryMessenger
      )
      
      notificationChannel?.setMethodCallHandler { [weak self] (call, result) in
        if call.method == "getAPNSToken" {
          let token = UserDefaults.standard.string(forKey: "apns_device_token")
          result(token)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    
    // Register for remote notifications (APNS)
    application.registerForRemoteNotifications()
    
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func configureTrialChannel(_ messenger: FlutterBinaryMessenger) {
    trialChannel = FlutterMethodChannel(
      name: "com.dhdsoftware.cashsense/subscription_offers",
      binaryMessenger: messenger
    )
    trialChannel?.setMethodCallHandler { call, result in
      guard call.method == "subscriptionOffers" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard #available(iOS 15.0, *) else {
        result(FlutterError(code: "UNAVAILABLE", message: "StoreKit 2 unavailable", details: nil))
        return
      }
      Task { @MainActor in
        do {
          let ids = ["cashsense.app.premium.monthly", "cashsense.app.premium.annual"]
          let products = try await Product.products(for: ids)
          var rows: [String: [String: Any]] = [:]
          for product in products {
            guard let subscription = product.subscription,
                  product.price > 0 else { continue }
            let renewal = subscription.subscriptionPeriod
            let monthly = product.id == ids[0]
            guard renewal.value == 1,
                  renewal.unit == (monthly ? .month : .year) else { continue }
            var row: [String: Any] = ["price": product.displayPrice]
            if let offer = subscription.introductoryOffer,
               await subscription.isEligibleForIntroOffer {
              // Do not mislabel a discounted paid introductory offer as a free trial.
              guard offer.paymentMode == .freeTrial, offer.price == 0,
                    offer.periodCount == 1, offer.period.value > 0 else { continue }
              let unit: String
              switch offer.period.unit {
              case .day: unit = "D"
              case .week: unit = "W"
              case .month: unit = "M"
              case .year: unit = "Y"
              @unknown default: continue
              }
              row["trialPeriod"] = "P\(offer.period.value)\(unit)"
            }
            rows[product.id] = row
          }
          result(rows)
        } catch {
          result(FlutterError(code: "STORE_QUERY_FAILED", message: "Unable to load subscription offers", details: nil))
        }
      }
    }
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    application.applicationIconBadgeNumber = 0
  }

  // Clear the app icon badge without removing delivered notifications.
  func clearBadge() {
    UIApplication.shared.applicationIconBadgeNumber = 0
  }

  // Set badge to specific number (e.g., unread count)
  func setBadge(count: Int) {
    UIApplication.shared.applicationIconBadgeNumber = count
  }

  func requestNotificationPermissions() {
    let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
    UNUserNotificationCenter.current().requestAuthorization(
      options: authOptions,
      completionHandler: { granted, error in
        _ = granted
        _ = error
      }
    )
  }
  
  // Handle notification when app is in foreground
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    // Show notification even when app is in foreground
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }
  
  // Handle notification tap
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    // FlutterAppDelegate forwards the response to Firebase Messaging so
    // onMessageOpenedApp/getInitialMessage can route to the bill due date.
    super.userNotificationCenter(
      center,
      didReceive: response,
      withCompletionHandler: completionHandler
    )
  }
  
  // Handle remote notification registration - APNS token for AWS SNS
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    // Convert token to hex string for AWS SNS
    let tokenParts = deviceToken.map { data in String(format: "%02.2hhx", data) }
    let token = tokenParts.joined()
    
    // Store token in UserDefaults to be accessed by Flutter
    UserDefaults.standard.set(token, forKey: "apns_device_token")
    
    // Send token to Flutter via MethodChannel
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "com.dhdsoftware.cashsense/notifications",
        binaryMessenger: controller.binaryMessenger
      )
      channel.invokeMethod("onAPNSToken", arguments: token)
    }
  }
  
  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("Failed to register for remote notifications: \(error)")
  }

  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    // Persist last background push timestamp (seconds since epoch)
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "last_bg_push")
    completionHandler(.newData)
  }
  
  // Background fetch handling removed — handled on Flutter side now
}
#endif
