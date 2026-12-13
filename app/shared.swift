import Foundation
import Security

// Shared by Zzz.app and ZzzHelper, which are built as separate binaries.

enum HelperID {
    static let app = "com.dwmkerr.zzz"
    static let helper = "com.dwmkerr.zzz.helper"

    /// Each side only talks to a binary with the given identifier signed by the same team,
    /// so another app can't drive the helper and a planted helper can't fool Zzz.
    static func requirement(identifier: String, teamID: String) -> String {
        "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(teamID)\""
    }
}

@objc protocol LidHelperProtocol {
    func setSleepDisabled(_ disabled: Bool, reply: @escaping (Bool) -> Void)
}

/// The Team ID this process is signed with, or nil for an ad-hoc build. Reading it at run
/// time means a contributor who signs with their own certificate gets a working helper.
func codeSigningTeamID() -> String? {
    var code: SecCode?
    var staticCode: SecStaticCode?
    var info: CFDictionary?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
          SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
          SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
    else { return nil }
    return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
}
