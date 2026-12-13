import Foundation

// ZzzHelper: a launchd daemon that runs as root so Zzz can change lid-closed sleep without
// a password. It does one thing, `pmset -a disablesleep 0|1`, and only for Zzz itself.

final class Helper: NSObject, NSXPCListenerDelegate, LidHelperProtocol {
    private let callerRequirement = codeSigningTeamID().map {
        HelperID.requirement(identifier: HelperID.app, teamID: $0)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // An ad-hoc helper has no team to check callers against, so it serves nobody.
        guard let callerRequirement else { return false }
        connection.setCodeSigningRequirement(callerRequirement)
        connection.exportedInterface = NSXPCInterface(with: LidHelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func setSleepDisabled(_ disabled: Bool, reply: @escaping (Bool) -> Void) {
        let pmset = Process()
        pmset.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        pmset.arguments = ["-a", "disablesleep", disabled ? "1" : "0"]
        do {
            try pmset.run()
            pmset.waitUntilExit()
            reply(pmset.terminationStatus == 0)
        } catch {
            reply(false)
        }
    }
}

let helper = Helper()
let listener = NSXPCListener(machServiceName: HelperID.helper)
listener.delegate = helper
listener.resume()
dispatchMain()
