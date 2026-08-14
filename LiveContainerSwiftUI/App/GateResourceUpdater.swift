import CryptoKit
import Foundation

struct GateResourceManifest: Codable {
    let md5: String
    let files: [GateResourceFile]
}

struct GateResourceFile: Codable {
    let path: String
    let md5: String
    let size: Int?
}

enum GateResourceUpdateState: Equatable {
    case idle
    case checking
    case downloading(current: Int, total: Int, file: String)
    case finished(message: String)
    case failed(message: String)
}

@MainActor
final class GateResourceUpdater: ObservableObject {
    @Published private(set) var state: GateResourceUpdateState = .idle
    @Published private(set) var isReady = false

    private let manifestURL = URL(string: "http://192.168.1.180/path/info.json")!
    private let fileManager = FileManager.default
    private var updateTask: Task<Void, Never>?

    func updateIfNeeded() {
        guard updateTask == nil, !isReady else { return }
        updateTask = Task {
            state = .checking
            do {
                let remote = try await downloadManifest()
                let local = try loadLocalManifest()
                if try local.map({ $0.md5 == remote.md5 && localFilesAreValid(remote) }) != true {
                    try await install(remote)
                    try await finish("資源更新完成")
                } else {
                    try await finish("資源已是最新版本")
                }
            } catch {
                state = .failed(message: error.localizedDescription)
            }
            updateTask = nil
        }
    }

    func restart() {
        updateTask?.cancel()
        updateTask = nil
        isReady = false
        state = .idle
        updateIfNeeded()
    }

    private func finish(_ message: String) async throws {
        state = .finished(message: message)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        state = .idle
        isReady = true
    }

    private var dataDirectory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InitData", isDirectory: true)
    }

    private var resourcesDirectory: URL {
        dataDirectory.appendingPathComponent("Resources", isDirectory: true)
    }

    private var localManifestURL: URL {
        dataDirectory.appendingPathComponent("info.json", isDirectory: false)
    }

    private func downloadManifest() async throws -> GateResourceManifest {
        var request = URLRequest(url: manifestURL)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response)
        return try JSONDecoder().decode(GateResourceManifest.self, from: data)
    }

    private func loadLocalManifest() throws -> GateResourceManifest? {
        guard fileManager.fileExists(atPath: localManifestURL.path) else { return nil }
        return try JSONDecoder().decode(
            GateResourceManifest.self,
            from: Data(contentsOf: localManifestURL)
        )
    }

    private func localFilesAreValid(_ manifest: GateResourceManifest) -> Bool {
        guard fileManager.fileExists(atPath: resourcesDirectory.path) else { return false }
        for file in manifest.files {
            guard let safePath = try? validatedRelativePath(file.path) else { return false }
            let localFile = resourcesDirectory.appendingPathComponent(safePath)
            guard fileManager.fileExists(atPath: localFile.path),
                  let data = try? Data(contentsOf: localFile),
                  md5(data) == file.md5.lowercased() else { return false }
        }
        return true
    }

    private func install(_ manifest: GateResourceManifest) async throws {
        let staging = dataDirectory.appendingPathComponent("Resources.download", isDirectory: true)
        if fileManager.fileExists(atPath: staging.path) { try fileManager.removeItem(at: staging) }
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)

        do {
            for (index, file) in manifest.files.enumerated() {
                try Task.checkCancellation()
                let safePath = try validatedRelativePath(file.path)
                state = .downloading(current: index + 1, total: manifest.files.count, file: safePath)
                let sourceURL = manifestURL.deletingLastPathComponent().appendingPathComponent(safePath)
                let (data, response) = try await URLSession.shared.data(from: sourceURL)
                try validate(response)
                guard md5(data) == file.md5.lowercased() else {
                    throw GateUpdateError.checksumMismatch(safePath)
                }
                let target = staging.appendingPathComponent(safePath)
                try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: target, options: .atomic)
            }

            try fileManager.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: resourcesDirectory.path) {
                try fileManager.removeItem(at: resourcesDirectory)
            }
            try fileManager.moveItem(at: staging, to: resourcesDirectory)
            try JSONEncoder().encode(manifest).write(to: localManifestURL, options: .atomic)
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw GateUpdateError.invalidResponse
        }
    }

    private func validatedRelativePath(_ path: String) throws -> String {
        let decoded = path.removingPercentEncoding ?? path
        guard !decoded.hasPrefix("/"),
              !decoded.split(separator: "/").contains(".."),
              !decoded.isEmpty else {
            throw GateUpdateError.invalidPath(path)
        }
        return decoded
    }

    private func md5(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private enum GateUpdateError: LocalizedError {
    case invalidResponse
    case invalidPath(String)
    case checksumMismatch(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "更新伺服器沒有回傳有效資料"
        case let .invalidPath(path):
            return "info.json 包含不安全路徑：\(path)"
        case let .checksumMismatch(path):
            return "檔案 MD5 驗證失敗：\(path)"
        }
    }
}
