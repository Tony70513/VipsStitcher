import Foundation
import VIPSKit

/// Starts libvips exactly once for the lifetime of the process.
@MainActor
enum VipsRuntime {
    private static var startupMessage: String?

    static func start() async -> String {
        if let startupMessage {
            return startupMessage
        }

        do {
            try VIPSImage.initialize()
            startupMessage = "libvips 已初始化"
        } catch {
            startupMessage = "libvips 初始化失败：\(error.localizedDescription)"
        }

        return startupMessage ?? "libvips 状态未知"
    }
}
