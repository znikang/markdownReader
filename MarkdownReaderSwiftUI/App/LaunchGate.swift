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
    private enum WorkspaceTab { case outline, mindMap, help }
    private enum Screen { case workspace, reader, editor }

    @State private var selectedTab: WorkspaceTab = .outline
    @State private var screen: Screen = .workspace
    @State private var markdown = "# Markdown 閱讀器\n\n請建立或匯入 Markdown 文件。"
    @State private var documentTitle = "未命名"
    @State private var currentFile: URL?
    @State private var localFiles: [URL] = []
    @State private var localFolders: [URL] = []
    @State private var activeFolder: URL?
    @State private var creatingFolder = false
    @State private var newFolderName = ""
    @State private var choosingFile = false
    @State private var requestingURL = false
    @State private var remoteURL = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedMindMapFile: URL?
    @State private var selectedMindMapNodeKey: String?
    @State private var selectedMindMapNodeTitle: String?
    @State private var confirmingMindMapEdit = false
    @State private var confirmingMindMapDelete = false
    @State private var isSelectingFiles = false
    @State private var selectedFilePaths = Set<String>()
    @State private var choosingMoveDestination = false
    @State private var isSidebarExpanded = false

    private var storageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MarkdownReader", isDirectory: true)
    }

    var body: some View {
        ZStack {
            Color(UIColor.systemGroupedBackground).ignoresSafeArea()
            switch screen {
            case .workspace:
                workspaceView
            case .reader:
                readerView
            case .editor:
                editorView
            }

            if isLoading {
                ProgressView("正在載入 Markdown…")
                    .padding(22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .onAppear(perform: refreshFiles)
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
        .alert("從網址下載", isPresented: $requestingURL) {
            TextField("https://example.com/readme.md", text: $remoteURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("下載並開啟") {
                loadRemoteMarkdown()
            }
        } message: {
            Text("輸入 Markdown 檔案網址")
        }
        .alert("新增資料夾", isPresented: $creatingFolder) {
            TextField("資料夾名稱", text: $newFolderName)
            Button("取消", role: .cancel) { newFolderName = "" }
            Button("建立", action: createFolder)
        } message: {
            Text("新資料夾會成為心智圖的根節點。")
        }
        .alert("無法開啟 Markdown", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "未知錯誤")
        }
        .confirmationDialog(
            "要編輯「\(selectedMindMapFile?.deletingPathExtension().lastPathComponent ?? "文件")」嗎？",
            isPresented: $confirmingMindMapEdit,
            titleVisibility: .visible
        ) {
            Button("進入編輯模式") { openSelectedMindMapForEditing() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("進入後可修改內容，必須按儲存才會寫入文件。")
        }
        .confirmationDialog(
            "確定刪除「\(selectedMindMapFile?.deletingPathExtension().lastPathComponent ?? "文件")」？",
            isPresented: $confirmingMindMapDelete,
            titleVisibility: .visible
        ) {
            Button("刪除文件", role: .destructive, action: deleteSelectedMindMapFile)
            Button("取消", role: .cancel) {}
        } message: {
            Text("刪除後無法從 App 內復原。")
        }
        .confirmationDialog(
            "搬移 \(selectedFilePaths.count) 個文件到…",
            isPresented: $choosingMoveDestination,
            titleVisibility: .visible
        ) {
            Button("根目錄") { moveSelectedFiles(to: storageURL) }
            ForEach(localFolders, id: \.path) { folder in
                Button(folder.lastPathComponent) { moveSelectedFiles(to: folder) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var workspaceView: some View {
        ZStack(alignment: .leading) {
            workspaceContent

            if isSidebarExpanded {
                Color.black.opacity(0.12)
                    .ignoresSafeArea()
                    .onTapGesture { closeSidebar() }

                workspaceSidebar
                    .transition(.move(edge: .leading).combined(with: .opacity))
                    .zIndex(1)
            } else {
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        Spacer()
                            .frame(height: max(0, geometry.size.height * 2 / 3 - 22))
                        Button {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                isSidebarExpanded = true
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .frame(width: 24, height: 44)
                                .background(.regularMaterial, in: Capsule())
                                .shadow(color: .black.opacity(0.16), radius: 4, x: 1, y: 1)
                        }
                        .accessibilityLabel("展開側邊欄")
                        Spacer(minLength: 0)
                    }
                }
                .frame(width: 30)
                .padding(.leading, 3)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: isSidebarExpanded)
    }

    private var workspaceSidebar: some View {
        VStack(spacing: 10) {
            Button(action: closeSidebar) {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 62, height: 30)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("收合側邊欄")

            workspaceTabButton(.outline, icon: "list.bullet.indent", title: "大綱")
            workspaceTabButton(.mindMap, icon: "point.3.connected.trianglepath.dotted", title: "心智圖")
            workspaceTabButton(.help, icon: "questionmark.circle", title: "說明")
            Spacer()
        }
        .padding(.vertical, 16)
        .frame(width: 76)
        .background(.regularMaterial)
        .shadow(color: .black.opacity(0.2), radius: 12, x: 5, y: 0)
    }

    private var workspaceContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text(workspaceTitle)
                    .font(.title2.bold())
                Spacer()
                if selectedTab == .outline {
                    Button(isSelectingFiles ? "取消" : "搬移") {
                        isSelectingFiles.toggle()
                        if !isSelectingFiles { selectedFilePaths.removeAll() }
                    }
                }
                if selectedTab != .help {
                    Menu {
                        Button("新增文件", systemImage: "square.and.pencil", action: newDocument)
                        Button("新增資料夾", systemImage: "folder.badge.plus") { creatingFolder = true }
                        Button("匯入 MD", systemImage: "doc.badge.plus") { choosingFile = true }
                        Button("從網址下載", systemImage: "link") { requestingURL = true }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                }
            }
            .padding()
            Divider()

            switch selectedTab {
            case .outline:
                outlineBrowser
            case .mindMap:
                mindMapPreview
            case .help:
                helpView
            }
        }
    }

    private func closeSidebar() {
        withAnimation(.easeInOut(duration: 0.22)) {
            isSidebarExpanded = false
        }
    }

    private var workspaceTitle: String {
        switch selectedTab {
        case .outline: return "本地資料"
        case .mindMap: return "心智圖預覽"
        case .help: return "使用說明"
        }
    }

    private func workspaceTabButton(_ tab: WorkspaceTab, icon: String, title: String) -> some View {
        Button {
            selectedTab = tab
            refreshFiles()
            closeSidebar()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title3)
                if isSidebarExpanded {
                    Text(title).font(.caption2)
                }
            }
            .foregroundColor(selectedTab == tab ? .white : .accentColor)
            .frame(width: isSidebarExpanded ? 62 : 28, height: isSidebarExpanded ? 58 : 36)
            .background(selectedTab == tab ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityLabel(title)
    }

    private var helpView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                helpSection(
                    title: "建立心智圖關聯",
                    icon: "point.3.connected.trianglepath.dotted",
                    description: "心智圖以目前資料夾內的文件標題作為節點。若文件沒有設定父節點，它會顯示在根層。",
                    example: "文件標題：3\n\n###### 2\n\n文件 3 的正文內容"
                )

                VStack(alignment: .leading, spacing: 9) {
                    Text("關聯結果").font(.headline)
                    Text("在文件「3」中加入 `###### 2`，表示文件 3 是文件 2 的子節點。父文件標題必須完全相同，包含大小寫與空格。")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("2\n└── 3")
                        .font(.system(.body, design: .monospaced))
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                    Label("六個 # 是本 App 保留的父節點指令，不會顯示在 Reader。", systemImage: "info.circle")
                        .font(.footnote).foregroundColor(.secondary)
                }
                .helpCard()

                helpSection(
                    title: "Markdown 標題",
                    icon: "textformat.size",
                    description: "一到五個 # 用於正文標題。# 後面必須加一個空格。六個 # 保留給心智圖關聯。",
                    example: "# 第一層標題\n## 第二層標題\n### 第三層標題"
                )

                helpSection(
                    title: "文字樣式",
                    icon: "bold.italic.underline",
                    description: "可使用粗體、斜體、刪除線與行內程式碼。",
                    example: "**粗體**\n*斜體*\n~~刪除線~~\n`行內程式碼`"
                )

                helpSection(
                    title: "清單與引用",
                    icon: "list.bullet",
                    description: "使用 - 建立項目清單、數字加句點建立編號清單、> 建立引用。",
                    example: "- 項目一\n- 項目二\n\n1. 第一項\n2. 第二項\n\n> 這是一段引用"
                )

                helpSection(
                    title: "表格",
                    icon: "tablecells",
                    description: "使用直線符號 | 分隔欄位，第二行用 --- 分隔標題與資料。:--- 代表靠左、:---: 代表置中、---: 代表靠右。目前 Reader 尚未提供表格版面渲染，會先以一般文字顯示。",
                    example: "| 標的 | 名稱 | 價格 |\n|:---|:---|---:|\n| XBI | 生技 ETF | $130.69 |\n| IBB | 生技 ETF | $166.83 |"
                )

                helpSection(
                    title: "連結、程式碼與分隔線",
                    icon: "link",
                    description: "連結使用方括號與小括號；三個反引號包住多行程式碼。在開頭的反引號後可寫 json、swift、javascript 或 bash 等語言名稱。三個減號可建立分隔線。目前 Reader 會顯示等寬程式碼框，但尚未提供語法著色與右上角語言標籤。",
                    example: "[OpenAI](\(LCEncodedText.openAIURL))\n\n```json\n{\n  \"ioredis\": \"^5.3.0\",\n  \"bcrypt\": \"^5.1.1\"\n}\n```\n\n```swift\nlet value = 1\n```\n\n---"
                )
            }
            .padding()
        }
    }

    private func helpSection(title: String, icon: String, description: String, example: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.headline)
            Text(description).fixedSize(horizontal: false, vertical: true)
            Text(example)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        }
        .helpCard()
    }

    private var outlineBrowser: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                if let activeFolder {
                    Button {
                        self.activeFolder = nil
                        clearMindMapSelection()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "chevron.left")
                            Image(systemName: "folder.fill")
                            Text(activeFolder.lastPathComponent).fontWeight(.semibold)
                            Spacer()
                            Text("返回").font(.caption).foregroundColor(.secondary)
                        }
                        .padding(13)
                    }
                    .buttonStyle(.plain)
                }

                if visibleOutlineFiles.isEmpty && (activeFolder != nil || localFolders.isEmpty) {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass").font(.system(size: 42)).foregroundColor(.secondary)
                        Text(activeFolder == nil ? "尚未建立 Markdown 文件" : "此資料夾尚無文件").foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                }
                if activeFolder == nil {
                    ForEach(localFolders, id: \.path) { folder in
                    Button {
                        activeFolder = folder
                        clearMindMapSelection()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill")
                                .foregroundColor(.accentColor)
                            Text(folder.lastPathComponent).fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(.secondary)
                        }
                        .padding(13)
                        .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                }
                    ForEach(visibleOutlineFiles, id: \.path) { file in
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            if isSelectingFiles {
                                toggleFileSelection(file)
                            } else {
                                openLocalFile(file)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: isSelectingFiles
                                      ? (selectedFilePaths.contains(file.path) ? "checkmark.circle.fill" : "circle")
                                      : "doc.text.fill")
                                    .foregroundColor(.accentColor)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(file.deletingPathExtension().lastPathComponent).fontWeight(.semibold)
                                    Text(file.lastPathComponent).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundColor(.secondary)
                            }
                            .padding(13)
                        }
                        .buttonStyle(.plain)

                        if !isSelectingFiles {
                            ForEach(outlineHeadings(for: file)) { heading in
                            Button { openLocalFile(file) } label: {
                                HStack(spacing: 8) {
                                    Rectangle()
                                        .fill(Color.accentColor.opacity(0.35))
                                        .frame(width: 12, height: 1)
                                    Text(heading.title)
                                        .font(.subheadline)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.leading, CGFloat(heading.level - 1) * 14 + 18)
                                .padding(.trailing, 12)
                                .padding(.vertical, 7)
                            }
                            .buttonStyle(.plain)
                        }
                        }
                    }
                    .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                }
                .padding()
            }

            if isSelectingFiles {
                Divider()
                HStack {
                    Text("已選取 \(selectedFilePaths.count) 個文件")
                        .font(.subheadline).foregroundColor(.secondary)
                    Spacer()
                    Button("全部") {
                        selectedFilePaths = Set(visibleOutlineFiles.map(\.path))
                    }
                    .buttonStyle(.bordered)
                    Button("搬移") { choosingMoveDestination = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedFilePaths.isEmpty)
                }
                .padding()
                .background(Color(UIColor.secondarySystemGroupedBackground))
            }
        }
    }

    private var visibleOutlineFiles: [URL] {
        let directory = activeFolder ?? storageURL
        return files(in: directory)
    }

    private func files(in directory: URL) -> [URL] {
        let directoryPath = directory.standardizedFileURL.resolvingSymlinksInPath().path
        return localFiles.filter {
            $0.deletingLastPathComponent()
                .standardizedFileURL
                .resolvingSymlinksInPath()
                .path == directoryPath
        }
    }

    private var mindMapPreview: some View {
        VStack(spacing: 0) {
            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .center, spacing: 18) {
                    Text(activeFolder?.lastPathComponent ?? "MarkdownReader")
                        .font(.headline)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .foregroundColor(.white)
                        .background(Color.accentColor, in: Capsule())

                    Rectangle().fill(Color.accentColor.opacity(0.5)).frame(width: 28, height: 2)

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(mindMapNodes) { node in
                            VStack(alignment: .leading, spacing: 7) {
                                Button {
                                    selectedMindMapFile = node.file
                                    selectedMindMapNodeKey = node.file.path
                                    selectedMindMapNodeTitle = node.title
                                } label: {
                                    HStack(spacing: 8) {
                                        if node.depth > 0 {
                                            Image(systemName: "arrow.turn.down.right")
                                                .font(.caption)
                                                .foregroundColor(.accentColor.opacity(0.7))
                                        }
                                        Image(systemName: selectedMindMapNodeKey == node.file.path ? "checkmark.circle.fill" : "circle")
                                            .foregroundColor(.accentColor)
                                        Text(node.title)
                                            .fontWeight(.medium)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                                    .background(
                                        selectedMindMapNodeKey == node.file.path
                                            ? Color.accentColor.opacity(0.16)
                                            : Color(UIColor.secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 10)
                                    )
                                }
                                .buttonStyle(.plain)
                                .padding(.leading, CGFloat(node.depth) * 28)
                            }
                        }
                    }
                }
                .padding(30)
                .frame(minWidth: 500, minHeight: 350, alignment: .leading)
            }

            if let selectedMindMapNodeTitle {
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已選取").font(.caption).foregroundColor(.secondary)
                        Text(selectedMindMapNodeTitle)
                            .font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    Spacer()
                    if let selectedMindMapFile {
                        Button("刪除", role: .destructive) { confirmingMindMapDelete = true }
                            .buttonStyle(.bordered)
                        Button("閱讀") { openLocalFile(selectedMindMapFile) }
                            .buttonStyle(.bordered)
                        Button("編輯") { confirmingMindMapEdit = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding()
                .background(Color(UIColor.secondarySystemGroupedBackground))
            }
        }
    }

    private var readerView: some View {
        VStack(spacing: 0) {
            HStack {
                Button { screen = .workspace } label: { Label("返回", systemImage: "chevron.left") }
                Spacer()
                Text(documentTitle).font(.headline).lineLimit(1)
                Spacer()
                Button("編輯") { screen = .editor }
            }
            .padding()
            .background(Color(UIColor.secondarySystemGroupedBackground))
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(markdownBlocks.enumerated()), id: \.offset) { _, block in
                        MarkdownBlockView(block: block)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(20)
            }
        }
    }

    private var editorView: some View {
        VStack(spacing: 0) {
            HStack {
                Button("取消") { screen = .reader }
                Spacer()
                TextField("文件名稱", text: $documentTitle)
                    .multilineTextAlignment(.center)
                    .font(.headline)
                Spacer()
                Button("儲存", action: saveDocument).font(.body.weight(.semibold))
            }
            .padding()
            .background(Color(UIColor.secondarySystemGroupedBackground))
            Divider()
            TextEditor(text: $markdown)
                .font(.system(.body, design: .monospaced))
                .padding(10)
                .autocorrectionDisabled()
        }
    }

    private var markdownBlocks: [MarkdownBlock] {
        let visibleMarkdown = markdown
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("###### ") }
            .joined(separator: "\n")
        return MarkdownBlock.parse(visibleMarkdown)
    }

    private var mindMapNodes: [MindMapDisplayNode] {
        var result: [MindMapDisplayNode] = []
        func appendGroup(_ files: [URL], baseDepth: Int) {
            let filesByTitle = Dictionary(uniqueKeysWithValues: files.map {
                ($0.deletingPathExtension().lastPathComponent, $0)
            })
            let titles = filesByTitle.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            let parents = Dictionary(uniqueKeysWithValues: titles.map { ($0, parentTitle(for: filesByTitle[$0]!)) })
            var children: [String: [String]] = [:]
            for title in titles {
                guard let parent = parents[title] ?? nil, parent != title, filesByTitle[parent] != nil else { continue }
                children[parent, default: []].append(title)
            }
            var visited = Set<String>()
            func append(_ title: String, depth: Int, ancestors: Set<String>) {
                guard !ancestors.contains(title), !visited.contains(title), let file = filesByTitle[title] else { return }
                visited.insert(title)
                result.append(MindMapDisplayNode(file: file, title: title, depth: depth))
                var next = ancestors
                next.insert(title)
                for child in children[title, default: []].sorted() { append(child, depth: depth + 1, ancestors: next) }
            }
            let roots = titles.filter {
                guard let parent = parents[$0] ?? nil else { return true }
                return parent == $0 || filesByTitle[parent] == nil
            }
            for root in roots { append(root, depth: baseDepth, ancestors: []) }
            for title in titles where !visited.contains(title) { append(title, depth: baseDepth, ancestors: []) }
        }

        let currentDirectory = activeFolder ?? storageURL
        appendGroup(files(in: currentDirectory), baseDepth: 0)
        return result
    }

    private func loadFile(_ url: URL) {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { url.stopAccessingSecurityScopedResource() }
        }

        do {
            try FileManager.default.createDirectory(at: storageURL, withIntermediateDirectories: true)
            let destination = uniqueDestination(for: url.lastPathComponent, in: activeFolder ?? storageURL)
            try Data(contentsOf: url).write(to: destination, options: .atomic)
            refreshFiles()
            openLocalFile(destination)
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
                let title = url.deletingPathExtension().lastPathComponent.isEmpty
                    ? "Markdown"
                    : url.deletingPathExtension().lastPathComponent
                let targetDirectory = activeFolder ?? storageURL
                try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
                let destination = uniqueDestination(for: "\(title).md", in: targetDirectory)
                try Data(text.utf8).write(to: destination, options: .atomic)
                refreshFiles()
                openLocalFile(destination)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func newDocument() {
        markdown = "# 新文件\n\n開始編輯內容…"
        documentTitle = "新文件"
        currentFile = nil
        screen = .editor
    }

    private func refreshFiles() {
        do {
            try FileManager.default.createDirectory(at: storageURL, withIntermediateDirectories: true)
            let rootItems = try FileManager.default.contentsOfDirectory(
                at: storageURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            localFolders = rootItems.filter {
                (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            let rootFiles = rootItems.filter { ["md", "markdown", "txt"].contains($0.pathExtension.lowercased()) }
            let folderFiles = try localFolders.flatMap { folder in
                try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                    .filter { ["md", "markdown", "txt"].contains($0.pathExtension.lowercased()) }
            }
            localFiles = (rootFiles + folderFiles)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createFolder() {
        let safeName = newFolderName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        newFolderName = ""
        guard !safeName.isEmpty else { return }
        do {
            var destination = storageURL.appendingPathComponent(safeName, isDirectory: true)
            var index = 2
            while FileManager.default.fileExists(atPath: destination.path) {
                destination = storageURL.appendingPathComponent("\(safeName)-\(index)", isDirectory: true)
                index += 1
            }
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            activeFolder = destination
            selectedMindMapFile = nil
            selectedMindMapNodeKey = destination.path
            selectedMindMapNodeTitle = destination.lastPathComponent
            refreshFiles()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearMindMapSelection() {
        selectedMindMapFile = nil
        selectedMindMapNodeKey = nil
        selectedMindMapNodeTitle = nil
    }

    private func toggleFileSelection(_ file: URL) {
        if selectedFilePaths.contains(file.path) {
            selectedFilePaths.remove(file.path)
        } else {
            selectedFilePaths.insert(file.path)
        }
    }

    private func moveSelectedFiles(to destinationFolder: URL) {
        var firstError: Error?
        for path in selectedFilePaths {
            let source = URL(fileURLWithPath: path)
            let sourceDirectory = source.deletingLastPathComponent().standardizedFileURL
            guard sourceDirectory != destinationFolder.standardizedFileURL else { continue }
            do {
                let destination = uniqueDestination(for: source.lastPathComponent, in: destinationFolder)
                try FileManager.default.moveItem(at: source, to: destination)
                if currentFile?.standardizedFileURL == source.standardizedFileURL {
                    currentFile = destination
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        selectedFilePaths.removeAll()
        isSelectingFiles = false
        refreshFiles()
        clearMindMapSelection()
        if let firstError { errorMessage = firstError.localizedDescription }
    }

    private func outlineHeadings(for file: URL) -> [MarkdownHeading] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.components(separatedBy: .newlines).compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let level = trimmed.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(level), trimmed.dropFirst(level).hasPrefix(" ") else { return nil }
            if level == 6 { return nil }
            return MarkdownHeading(level: level, title: String(trimmed.dropFirst(level + 1)))
        }
    }

    private func parentTitle(for file: URL) -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("###### ") else { continue }
            let parent = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            return parent.isEmpty ? nil : parent
        }
        return nil
    }

    private func openLocalFile(_ url: URL) {
        do {
            markdown = try String(contentsOf: url, encoding: .utf8)
            documentTitle = url.deletingPathExtension().lastPathComponent
            currentFile = url
            screen = .reader
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openSelectedMindMapForEditing() {
        guard let selectedMindMapFile else { return }
        openLocalFile(selectedMindMapFile)
        if currentFile != nil { screen = .editor }
    }

    private func deleteSelectedMindMapFile() {
        guard let file = selectedMindMapFile else { return }
        do {
            try FileManager.default.removeItem(at: file)
            if currentFile?.standardizedFileURL == file.standardizedFileURL {
                currentFile = nil
            }
            clearMindMapSelection()
            refreshFiles()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveDocument() {
        do {
            try FileManager.default.createDirectory(at: storageURL, withIntermediateDirectories: true)
            let safeName = documentTitle
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ":", with: "-")
            let filename = "\(safeName.isEmpty ? "未命名" : safeName).md"
            let targetDirectory = currentFile?.deletingLastPathComponent() ?? activeFolder ?? storageURL
            let requestedDestination = targetDirectory.appendingPathComponent(filename)
            let destination: URL

            if let currentFile, currentFile.standardizedFileURL != requestedDestination.standardizedFileURL {
                destination = FileManager.default.fileExists(atPath: requestedDestination.path)
                    ? uniqueDestination(for: filename, in: targetDirectory)
                    : requestedDestination
            } else {
                destination = currentFile ?? uniqueDestination(for: filename, in: targetDirectory)
            }

            try Data(markdown.utf8).write(to: destination, options: .atomic)
            if let currentFile,
               currentFile.standardizedFileURL != destination.standardizedFileURL,
               FileManager.default.fileExists(atPath: currentFile.path) {
                try FileManager.default.removeItem(at: currentFile)
            }
            currentFile = destination
            documentTitle = destination.deletingPathExtension().lastPathComponent
            refreshFiles()
            screen = .reader
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func uniqueDestination(for filename: String, in directory: URL) -> URL {
        var destination = directory.appendingPathComponent(filename)
        let stem = destination.deletingPathExtension().lastPathComponent
        let ext = destination.pathExtension
        var index = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(stem)-\(index)\(ext.isEmpty ? "" : ".\(ext)")")
            index += 1
        }
        return destination
    }
}

private struct MarkdownHeading: Identifiable {
    let id = UUID()
    let level: Int
    let title: String
}

private extension View {
    func helpCard() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct MindMapDisplayNode: Identifiable {
    var id: String { file.path }
    let file: URL
    let title: String
    let depth: Int
}

private enum MarkdownTableAlignment {
    case leading
    case center
    case trailing

    var swiftUIAlignment: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

private enum MarkdownBlock {
    case heading(Int, String)
    case paragraph(String)
    case bullet(String)
    case numbered(String, String)
    case quote(String)
    case code(String)
    case table(headers: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
    case divider

    static func parse(_ source: String) -> [MarkdownBlock] {
        let lines = source.components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String] = []
        var inCode = false

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(paragraph.joined(separator: " ")))
            paragraph.removeAll()
        }

        var lineIndex = 0
        while lineIndex < lines.count {
            let line = lines[lineIndex]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(code.joined(separator: "\n")))
                    code.removeAll()
                } else {
                    flushParagraph()
                }
                inCode.toggle()
                lineIndex += 1
                continue
            }
            if inCode {
                code.append(line)
                lineIndex += 1
                continue
            }

            if let headers = parseTableRow(trimmed),
               lineIndex + 1 < lines.count,
               let alignments = parseTableDelimiter(
                   lines[lineIndex + 1].trimmingCharacters(in: .whitespaces),
                   columnCount: headers.count
               ) {
                flushParagraph()
                lineIndex += 2
                var rows: [[String]] = []
                while lineIndex < lines.count,
                      let row = parseTableRow(lines[lineIndex].trimmingCharacters(in: .whitespaces)) {
                    rows.append(normalizedTableRow(row, columnCount: headers.count))
                    lineIndex += 1
                }
                blocks.append(.table(headers: headers, alignments: alignments, rows: rows))
                continue
            } else if trimmed.isEmpty {
                flushParagraph()
            } else if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.divider)
            } else if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(heading.level, heading.text))
            } else if trimmed.hasPrefix("> ") {
                flushParagraph()
                blocks.append(.quote(String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                flushParagraph()
                blocks.append(.bullet(String(trimmed.dropFirst(2))))
            } else if let item = parseNumbered(trimmed) {
                flushParagraph()
                blocks.append(.numbered(item.number, item.text))
            } else {
                paragraph.append(trimmed)
            }
            lineIndex += 1
        }
        flushParagraph()
        if inCode, !code.isEmpty { blocks.append(.code(code.joined(separator: "\n"))) }
        return blocks
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        let count = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(count), line.dropFirst(count).hasPrefix(" ") else { return nil }
        return (count, String(line.dropFirst(count + 1)))
    }

    private static func parseNumbered(_ line: String) -> (number: String, text: String)? {
        guard let separator = line.firstIndex(of: ".") else { return nil }
        let number = String(line[..<separator])
        let rest = line[line.index(after: separator)...]
        guard !number.isEmpty, number.allSatisfy(\.isNumber), rest.hasPrefix(" ") else { return nil }
        return (number, String(rest.dropFirst()))
    }

    private static func parseTableRow(_ line: String) -> [String]? {
        guard line.contains("|") else { return nil }
        var content = line[...]
        if content.first == "|" { content = content.dropFirst() }
        if content.last == "|" { content = content.dropLast() }
        let cells = content
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count >= 2 ? cells : nil
    }

    private static func parseTableDelimiter(_ line: String, columnCount: Int) -> [MarkdownTableAlignment]? {
        guard let cells = parseTableRow(line), cells.count == columnCount else { return nil }
        var alignments: [MarkdownTableAlignment] = []
        for cell in cells {
            var marker = cell
            let leadingColon = marker.hasPrefix(":")
            let trailingColon = marker.hasSuffix(":")
            if leadingColon { marker.removeFirst() }
            if trailingColon, !marker.isEmpty { marker.removeLast() }
            guard marker.count >= 3, marker.allSatisfy({ $0 == "-" }) else { return nil }
            if leadingColon && trailingColon {
                alignments.append(.center)
            } else if trailingColon {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    private static func normalizedTableRow(_ row: [String], columnCount: Int) -> [String] {
        if row.count == columnCount { return row }
        if row.count > columnCount { return Array(row.prefix(columnCount)) }
        return row + Array(repeating: "", count: columnCount - row.count)
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case let .heading(level, value):
            Text(inline(value))
                .font(headingFont(level))
                .fontWeight(level <= 2 ? .bold : .semibold)
                .padding(.top, level == 1 ? 8 : 3)
        case let .paragraph(value):
            Text(inline(value))
                .font(.body)
                .lineSpacing(5)
        case let .bullet(value):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("•").fontWeight(.bold)
                Text(inline(value)).lineSpacing(4)
            }
        case let .numbered(number, value):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text("\(number).").fontWeight(.semibold)
                Text(inline(value)).lineSpacing(4)
            }
        case let .quote(value):
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor.opacity(0.65))
                    .frame(width: 4)
                Text(inline(value))
                    .foregroundStyle(.secondary)
                    .font(.body.italic())
            }
            .padding(.vertical, 3)
        case let .code(value):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(value)
                    .font(.system(.callout, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        case let .table(headers, alignments, rows):
            MarkdownTableView(headers: headers, alignments: alignments, rows: rows)
        case .divider:
            Divider().padding(.vertical, 4)
        }
    }

    private func inline(_ value: String) -> AttributedString {
        (try? AttributedString(
            markdown: value,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(value)
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .largeTitle
        case 2: return .title
        case 3: return .title2
        case 4: return .title3
        default: return .headline
        }
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let alignments: [MarkdownTableAlignment]
    let rows: [[String]]

    private var columnWidths: [CGFloat] {
        headers.indices.map { column in
            let values = [headers[column]] + rows.compactMap { row in
                row.indices.contains(column) ? row[column] : nil
            }
            let longest = values.map(\.count).max() ?? 0
            return min(max(CGFloat(longest) * 10 + 30, 110), 260)
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            if #available(iOS 16.0, *) {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(headers.indices, id: \.self) { column in
                            cell(headers[column], column: column, isHeader: true)
                        }
                    }
                    ForEach(rows.indices, id: \.self) { rowIndex in
                        GridRow {
                            ForEach(headers.indices, id: \.self) { column in
                                cell(rows[rowIndex][column], column: column, isHeader: false)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 0) {
                    legacyRow(headers, isHeader: true)
                    ForEach(rows.indices, id: \.self) { rowIndex in
                        legacyRow(rows[rowIndex], isHeader: false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func cell(_ value: String, column: Int, isHeader: Bool) -> some View {
        Text(markdownInline(value))
            .fontWeight(isHeader ? .semibold : .regular)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(width: columnWidths[column], alignment: isHeader ? .leading : alignments[column].swiftUIAlignment)
            .frame(maxHeight: .infinity, alignment: isHeader ? .leading : alignments[column].swiftUIAlignment)
            .background(isHeader ? Color(UIColor.secondarySystemGroupedBackground) : Color(UIColor.systemBackground))
            .overlay(Rectangle().stroke(Color.secondary.opacity(0.25), lineWidth: 0.5))
    }

    private func legacyRow(_ values: [String], isHeader: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(headers.indices, id: \.self) { column in
                cell(values[column], column: column, isHeader: isHeader)
            }
        }
    }

    private func markdownInline(_ value: String) -> AttributedString {
        (try? AttributedString(
            markdown: value,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(value)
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
