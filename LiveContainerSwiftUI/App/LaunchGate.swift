import SwiftUI

enum LaunchGateRoute: Equatable {
    case pageA
    case pageB(userId: String?, token: String?)
    case liveContainer
}

@MainActor
final class LaunchGateRouter: ObservableObject {
    @Published private(set) var route: LaunchGateRoute
    @Published private(set) var markerStatus: String

    private let fileManager = FileManager.default
    private let markerURL: URL

    private static func launchPassword() -> String {
        let encoded: [UInt8] = [47, 4, 5, 4, 31, 7, 4, 4, 0]
        return String(bytes: encoded.map { $0 ^ 0x6B }, encoding: .utf8)!
    }

    init() {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        markerURL = documents
            .appendingPathComponent("InitData", isDirectory: true)
            .appendingPathComponent("initd", isDirectory: false)

        if fileManager.fileExists(atPath: markerURL.path) {
            route = .pageB(userId: nil, token: nil)
            markerStatus = "initd 已存在：Documents/InitData/initd"
        } else {
            route = .pageA
            markerStatus = "initd 尚未建立"
        }
    }

    @discardableResult
    func handle(url: URL) -> Bool {
        guard url.scheme?.lowercased() == "modelonerun",
              url.host?.lowercased() == "runfunc",
              let password = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name == "Password" })?
                .value,
              password == Self.launchPassword() else {
            return false
        }

        do {
            let directory = markerURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            if !fileManager.fileExists(atPath: markerURL.path) {
                try Data("initialized\n".utf8).write(to: markerURL, options: .atomic)
            }
            markerStatus = "initd 已建立：Documents/InitData/initd"
        } catch {
            markerStatus = "initd 建立失敗：\(error.localizedDescription)"
        }

        route = .pageB(userId: nil, token: nil)
        return true
    }

    func enterLiveContainer() {
        route = .liveContainer
    }
}

struct LaunchGateView: View {
    @StateObject private var router = LaunchGateRouter()
    @StateObject private var updater = GateResourceUpdater()

    var body: some View {
        Group {
            switch router.route {
            case .pageA:
                LaunchPageA()
            case let .pageB(userId, token):
                LaunchPageB(
                    userId: userId,
                    token: token,
                    markerStatus: router.markerStatus,
                    updater: updater
                )
            case .liveContainer:
                LCTabView()
            }
        }
        .onOpenURL { url in
            if router.handle(url: url) {
                updater.restart()
            }
        }
        .onChange(of: updater.isReady) { ready in
            if ready {
                router.enterLiveContainer()
            }
        }
    }
}

private struct LaunchPageA: View {
    var body: some View {
        ZStack {
            Color.blue.opacity(0.12).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("A")
                    .font(.system(size: 72, weight: .bold))
                Text("一般啟動首頁")
                    .font(.title2)
                Text("使用授權連結開啟即可進入")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding()
        }
    }
}

private struct LaunchPageB: View {
    let userId: String?
    let token: String?
    let markerStatus: String
    @ObservedObject var updater: GateResourceUpdater

    var body: some View {
        ZStack {
            Color.green.opacity(0.12).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("B")
                    .font(.system(size: 72, weight: .bold))
                Text("Scheme 啟動首頁")
                    .font(.title2)
                if let userId { Text("userId: \(userId)") }
                if let token { Text("token: \(token)") }
                Text(markerStatus)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()

            GateResourceUpdateDialog(updater: updater)
        }
        .task {
            updater.updateIfNeeded()
        }
    }
}

private struct GateResourceUpdateDialog: View {
    @ObservedObject var updater: GateResourceUpdater

    var body: some View {
        if updater.state != .idle {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                switch updater.state {
                case .idle:
                    EmptyView()
                case .checking:
                    ProgressView()
                    Text("正在檢查資源版本…")
                case let .downloading(current, total, file):
                    ProgressView(value: Double(current), total: Double(max(total, 1)))
                    Text("正在更新資源 \(current)/\(total)")
                    Text(file).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                case let .importingCertificate(file):
                    ProgressView()
                    Text("正在匯入開發者憑證…")
                    Text(file).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                case let .finished(message):
                    Image(systemName: "checkmark.circle.fill")
                        .font(.largeTitle).foregroundStyle(.green)
                    Text(message)
                case let .failed(message):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle).foregroundStyle(.orange)
                    Text("資源更新失敗").font(.headline)
                    Text(message)
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重試") { updater.restart() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: 290)
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .padding()
        }
    }
}
