import Foundation

public enum AppIdentity {
  public static let bundleID = "dev.tian.mac-explorer"
  public static let validationBundleID = "dev.tian.mac-explorer.validation"
  public static let legacyBundleIDs: Set<String> = [
    "local.macexplorer.desktop",
    "local.macexplorer.native-prototype",
    "local.macexplorer.native-validation",
  ]
  public static let appName = "Mac Explorer"
  public static let appBundleName = "Mac Explorer.app"
  public static let applicationSupportFolder = "Mac Explorer Custom"
}
