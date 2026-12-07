import Foundation

/// Launch arguments used only to drive the app in the simulator during development
/// (e.g. `-autotest local -automoves e2e4,e7e5`). Release builds ignore every flag.
enum LaunchFlags {
    static func contains(_ flag: String) -> Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains(flag)
        #else
        return false
        #endif
    }

    static func value(after flag: String) -> String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
        #else
        return nil
        #endif
    }
}
