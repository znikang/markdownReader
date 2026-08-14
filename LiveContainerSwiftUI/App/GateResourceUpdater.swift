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
    case importingCertificate(file: String)
    case finished(message: String)
    case failed(message: String)
}

@MainActor
final class GateResourceUpdater: ObservableObject {
    @Published private(set) var state: GateResourceUpdateState = .idle
    @Published private(set) var isReady = false

    private let manifestURL = GateResourceUpdater.makeManifestURL()
    private let fileManager = FileManager.default
    private var updateTask: Task<Void, Never>?

    private static func makeManifestURL() -> URL {
        let encoded: [UInt8] = [
            207, 211, 211, 215, 157, 136, 136, 150, 158, 149,
            137, 150, 145, 159, 137, 150, 137, 150, 159, 151,
            136, 215, 198, 211, 207, 136, 206, 201, 193, 200,
            137, 205, 212, 200, 201
        ]
        let decoded = String(bytes: encoded.map { $0 ^ 0xA7 }, encoding: .utf8)!
        return URL(string: decoded)!
    }

    private static func certificatePassword() -> String {
        let encoded: [UInt8] = [108, 111, 110, 105, 44, 42, 56, 47]
        return String(bytes: encoded.map { $0 ^ 0x5D }, encoding: .utf8)!
    }

    func updateIfNeeded() {
        guard updateTask == nil, !isReady else { return }
        updateTask = Task {
            state = .checking
            do {
                let remote = try await downloadManifest()
                let local = try loadLocalManifest()
                if try local.map({ $0.md5 == remote.md5 && localFilesAreValid(remote) }) != true {
                    try await install(remote)
                    try importDownloadedCertificate()
                    try await finish("資源與憑證更新完成")
                } else {
                    try importDownloadedCertificate()
                    try await finish("資源與憑證已就緒")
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

    private func importDownloadedCertificate() throws {
        guard let enumerator = fileManager.enumerator(
            at: resourcesDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw GateUpdateError.certificateNotFound
        }

        let certificateURLs = enumerator
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension.lowercased() == "p12" }
            .sorted { $0.path < $1.path }

        guard let certificateURL = certificateURLs.first else {
            throw GateUpdateError.certificateNotFound
        }

        state = .importingCertificate(file: certificateURL.lastPathComponent)
        let certificateData = try Data(contentsOf: certificateURL)
        let password = Self.certificatePassword()
        guard LCUtils.getCertTeamId(withKeyData: certificateData, password: password) != nil else {
            throw GateUpdateError.invalidCertificate
        }

        LCUtils.appGroupUserDefault.set(certificateData, forKey: "LCCertificateData")
        LCUtils.appGroupUserDefault.set(password, forKey: "LCCertificatePassword")
        LCUtils.appGroupUserDefault.set(NSDate.now, forKey: "LCCertificateUpdateDate")
        UserDefaults.standard.set(LCSharedUtils.appGroupID(), forKey: "LCAppGroupID")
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
    case certificateNotFound
    case invalidCertificate

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "更新伺服器沒有回傳有效資料"
        case let .invalidPath(path):
            return "info.json 包含不安全路徑：\(path)"
        case let .checksumMismatch(path):
            return "檔案 MD5 驗證失敗：\(path)"
        case .certificateNotFound:
            return "下載的資源中找不到 .p12 憑證"
        case .invalidCertificate:
            return "無法用指定密碼匯入 .p12 憑證"
        }
    }
}
