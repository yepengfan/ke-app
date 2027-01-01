import CoreText
import Network
import SwiftUI
import Synchronization

/// 大字用的宋体。Mac 自带；iOS 不自带，但系统可以从 Apple 下载同一套，约 44 MB，所有 app 共用一份。
/// 没下载好之前用系统的衬线体，汉字会是苹方。每行都有固定的高度，汉字又一样宽，换字体时版面不动。
@Observable
final class SongFont {
    static let shared = SongFont()

    private(set) var isReady: Bool
    /// 有结果了，或者不值得再等。第一次画之前先等一下，免得每次打开都闪一下。
    private(set) var isSettled: Bool
    @ObservationIgnored private var isLoading = false

    private nonisolated static let names = ["STSongti-SC-Bold", "STSongti-SC-Regular"]

    private init() {
        #if os(macOS)
            (isReady, isSettled) = (true, true)
        #else
            (isReady, isSettled) = (false, false)
        #endif
    }

    /// 下载过的，十分之一秒就好；没有网络或者失败了，下次回到 app 时再试。
    func load() async {
        guard !isReady, !isLoading else { return }
        isLoading = true
        let patience = Task {
            try? await Task.sleep(for: .milliseconds(400))
            isSettled = true
        }
        var isFound = false
        if Self.isAllowed { isFound = await Self.match(canDownload: await Self.isFreeNetwork()) }
        patience.cancel()
        (isReady, isSettled, isLoading) = (isFound, true, false)
    }

    func font(_ size: CGFloat, bold: Bool) -> Font {
        guard isReady else { return .system(size: size, weight: bold ? .semibold : .regular, design: .serif) }
        return Font(CTFontCreateWithName(Self.names[bold ? 0 : 1] as CFString, size, nil))
    }

    /// 开发版用来看没有宋体时的样子。
    private static var isAllowed: Bool {
        #if DEBUG
            !ProcessInfo.processInfo.arguments.contains("--without-song")
        #else
            true
        #endif
    }

    /// 蜂窝网络、个人热点、低数据模式时不下载，不替用户花流量。
    private nonisolated static func isFreeNetwork() async -> Bool {
        for await path in NWPathMonitor() { return path.status == .satisfied && !path.isExpensive && !path.isConstrained }
        return false
    }

    private nonisolated static func match(canDownload: Bool) async -> Bool {
        let wanted = names.map { CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: $0] as CFDictionary) }
        let answer = Once()
        return await withCheckedContinuation { waiting in
            let isStarted = CTFontDescriptorMatchFontDescriptorsWithProgressHandler(wanted as CFArray, nil) { state, _ in
                switch state {
                case .willBeginDownloading where !canDownload:
                    if answer.claim() { waiting.resume(returning: false) }
                    return false
                case .didFinish, .didFailWithError:
                    if answer.claim() { waiting.resume(returning: names.allSatisfy(isInstalled)) }
                default: break
                }
                return true
            }
            if !isStarted, answer.claim() { waiting.resume(returning: false) }
        }
    }

    private nonisolated static func isInstalled(_ name: String) -> Bool {
        CTFontCopyPostScriptName(CTFontCreateWithName(name as CFString, 12, nil)) as String == name
    }

    /// 系统会回报好几次，只算第一次。
    private nonisolated final class Once: Sendable {
        private let isTaken = Mutex(false)
        func claim() -> Bool {
            isTaken.withLock { isTaken in
                defer { isTaken = true }
                return !isTaken
            }
        }
    }
}

extension Font {
    static func song(_ size: CGFloat, bold: Bool = false) -> Font { SongFont.shared.font(size, bold: bold) }
}
