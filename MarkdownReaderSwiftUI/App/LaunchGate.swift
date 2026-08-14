import SwiftUI
import UniformTypeIdentifiers

enum LaunchGateRoute: Equatable {
    case pageA
    case pageB(userId: String?, token: String?)
    case markdownReader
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

    func enterMarkdownReader() {
        route = .markdownReader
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
            case .markdownReader:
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
                router.enterMarkdownReader()
            }
        }
    }
}

private struct LaunchPageA: View {
    @State private var markdown = "# Markdown 閱讀器\n\n請從檔案開啟 `.md`，或輸入網址下載 Markdown。"
    @State private var documentTitle = "Markdown"
    @State private var choosingFile = false
    @State private var requestingURL = false
    @State private var remoteURL = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationView {
            ZStack {
                Color(UIColor.systemGroupedBackground).ignoresSafeArea()
                ScrollView {
                    Text(renderedMarkdown)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding()
                }

                if isLoading {
                    ProgressView("正在載入 Markdown…")
                        .padding(22)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .navigationTitle(documentTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            choosingFile = true
                        } label: {
                            Label("開啟 MD 檔", systemImage: "doc")
                        }
                        Button {
                            requestingURL = true
                        } label: {
                            Label("從網址開啟", systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .fileImporter(
            isPresented: $choosingFile,
            allowedContentTypes: [UTType(filenameExtension: "md") ?? .plainText, .plainText]
        ) { result in
            switch result {
            case let .success(url):
                loadFile(url)
            case let .failure(error):
                errorMessage = error.localizedDescription
            }
        }
        .alert("從網址開啟", isPresented: $requestingURL) {
            TextField("https://example.com/readme.md", text: $remoteURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("開啟") {
                loadRemoteMarkdown()
            }
        } message: {
            Text("輸入 Markdown 檔案網址")
        }
        .alert("無法開啟 Markdown", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "未知錯誤")
        }
    }

    private var renderedMarkdown: AttributedString {
        (try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .full)
        )) ?? AttributedString(markdown)
    }

    private func loadFile(_ url: URL) {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { url.stopAccessingSecurityScopedResource() }
        }

        do {
            markdown = try String(contentsOf: url, encoding: .utf8)
            documentTitle = url.deletingPathExtension().lastPathComponent
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadRemoteMarkdown() {
        let input = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: input),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            errorMessage = "請輸入有效的 HTTP 或 HTTPS 網址"
            return
        }

        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode) else {
                    throw MarkdownReaderError.invalidResponse
                }
                guard let text = String(data: data, encoding: .utf8) else {
                    throw MarkdownReaderError.invalidEncoding
                }
                markdown = text
                documentTitle = url.deletingPathExtension().lastPathComponent.isEmpty
                    ? "Markdown"
                    : url.deletingPathExtension().lastPathComponent
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private enum MarkdownReaderError: LocalizedError {
    case invalidResponse
    case invalidEncoding

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "伺服器沒有回傳有效的 Markdown 檔案"
        case .invalidEncoding:
            return "Markdown 檔案不是 UTF-8 編碼"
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
