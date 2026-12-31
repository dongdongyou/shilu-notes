import SwiftUI
import SwiftData
import AVFoundation
#if os(macOS)
import AppKit
#endif
#if os(iOS)
import UIKit
#endif

// MARK: - 拾绿配色

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }

    static let canvas = Color(hex: 0x0E2A1E)   // 背景最深处
    static let deep = Color(hex: 0x1C4837)     // 深绿
    static let brand = Color(hex: 0x9FD9B4)    // 浅绿高亮
    static let sage = Color(hex: 0x8FBE9F)     // 浅绿点缀
    static let lime = Color(hex: 0xDDF3AF)     // 浅绿点缀
    static let mint = Color(hex: 0xA8E6CF)     // 薄荷
    static let ink = Color(hex: 0xF3FAEF)      // 主文字：浅绿白
    static let inkSoft = Color(hex: 0xD8EBD9)  // 正文：浅绿白
    static let muted = Color.white.opacity(0.68) // 次要文字：浅色半透明
}

// MARK: - 毛玻璃参数

/// 所有毛玻璃共用同一份透明度设置，改一处即可全局实时刷新。
private enum GlassStyle {
    static let storageKey = "shilu.glass.opacity"
    static let defaultOpacity = 0.10
    static let range: ClosedRange<Double> = 0.02...0.6
}

// MARK: - 毛玻璃材质

/// 玻璃面板：iOS 26 / macOS 26+ 优先使用系统 Liquid Glass 的 `.glassEffect()`，
/// 低版本回退到 ultraThinMaterial 毛玻璃（模糊 + 半透明着色 + 细描边 + 柔和阴影）。
/// 透明度由 @AppStorage 驱动，头部滑杆可实时调节所有面板。
private struct GlassPanel<S: InsettableShape>: ViewModifier {
    @AppStorage(GlassStyle.storageKey) private var glassOpacity: Double = GlassStyle.defaultOpacity

    var shape: S
    var tint: Color = .white
    var shadowOpacity: Double = 0.10
    var shadowRadius: CGFloat = 16
    var shadowY: CGFloat = 8
    var strokeAccent: Color? = nil

    private var level: Double {
        min(max(glassOpacity, GlassStyle.range.lowerBound), GlassStyle.range.upperBound)
    }

    /// 玻璃越不透明，磨砂底越实；低透明度时尽量透出背景。
    private var materialOpacity: Double {
        0.28 + (level - GlassStyle.range.lowerBound) / (GlassStyle.range.upperBound - GlassStyle.range.lowerBound) * 0.42
    }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content
                .glassEffect(.clear.tint(tint.opacity(min(level * 0.35, 0.12))), in: shape)
        } else {
            content
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .opacity(materialOpacity)
                        .overlay(shape.fill(tint.opacity(level * 0.6)))
                        .overlay(shape.strokeBorder(strokeGradient, lineWidth: 0.6))
                        .shadow(color: Color.deep.opacity(shadowOpacity * 0.45), radius: shadowRadius, x: 0, y: shadowY)
                }
        }
    }

    private var strokeGradient: LinearGradient {
        if let strokeAccent {
            return LinearGradient(
                colors: [strokeAccent.opacity(0.45), Color.white.opacity(0.2)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color.white.opacity(0.45), Color.white.opacity(0.15)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

private extension View {
    func glassPanel(
        cornerRadius: CGFloat = 24,
        tint: Color = .white,
        shadowOpacity: Double = 0.10,
        shadowY: CGFloat = 7,
        strokeAccent: Color? = nil
    ) -> some View {
        modifier(GlassPanel(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tint: tint,
            shadowOpacity: shadowOpacity,
            shadowY: shadowY,
            strokeAccent: strokeAccent
        ))
    }

    func glassCapsule(
        tint: Color = .white,
        shadowOpacity: Double = 0.14,
        shadowY: CGFloat = 7,
        strokeAccent: Color? = nil
    ) -> some View {
        modifier(GlassPanel(
            shape: Capsule(),
            tint: tint,
            shadowOpacity: shadowOpacity,
            shadowY: shadowY,
            strokeAccent: strokeAccent
        ))
    }
}

// MARK: - 森林背景（动态视频循环，固定铺满）

/// 全局唯一的循环播放器：所有背景视图共用同一个 AVQueuePlayer，避免重复创建解码资源。
private final class BackgroundVideoPlayer {
    static let shared: BackgroundVideoPlayer? = {
        #if os(macOS)
        let videoName = "background-mac"
        #else
        let videoName = "background"
        #endif
        guard let url = Bundle.main.url(forResource: videoName, withExtension: "mp4") else {
            return nil
        }
        return BackgroundVideoPlayer(url: url)
    }()

    let player: AVQueuePlayer
    private let looper: AVPlayerLooper

    private init(url: URL) {
        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer()
        player.isMuted = true
        player.actionAtItemEnd = .none
        self.player = player
        self.looper = AVPlayerLooper(player: player, templateItem: item)
        player.play()
    }
}

#if os(iOS)
/// 无控件、不接收触摸，AVPlayerLayer 铺满并裁剪。
private struct VideoPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            playerLayer.videoGravity = .resizeAspectFill
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    }
}
#elseif os(macOS)
private struct VideoPlayerLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ nsView: PlayerView, context: Context) {
        if nsView.playerLayer.player !== player {
            nsView.playerLayer.player = player
        }
    }

    final class PlayerView: NSView {
        private let _playerLayer = AVPlayerLayer()

        var playerLayer: AVPlayerLayer { _playerLayer }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            _playerLayer.videoGravity = .resizeAspectFill
            _playerLayer.backgroundColor = NSColor.clear.cgColor
            layer = _playerLayer
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    }
}
#endif

private struct LeafBackground: View {
    /// Assets 里没有 background.mp4 时回退到静图 background / background-mac，再回退到浅绿渐变，不崩。
    private static let imageName: String = {
        #if os(macOS)
        return "background-mac"
        #elseif os(iOS)
        return "background"
        #else
        return ""
        #endif
    }()

    private static let hasBackgroundImage: Bool = {
        #if os(macOS)
        return NSImage(named: imageName) != nil
        #elseif os(iOS)
        return UIImage(named: imageName) != nil
        #else
        return false
        #endif
    }()

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack {
                if let player = BackgroundVideoPlayer.shared?.player {
                    VideoPlayerLayerView(player: player)
                        .frame(width: w, height: h)
                        .clipped()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                } else if Self.hasBackgroundImage {
                    Image(Self.imageName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: w, height: h)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            Color.canvas,
                            Color(hex: 0x143526),
                            Color(hex: 0x1B4634),
                            Color(hex: 0x275B45)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: w, height: h)
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .ignoresSafeArea()
        .onAppear {
            // 从后台返回等场景下确保继续播放；已播放时调用无副作用。
            BackgroundVideoPlayer.shared?.player.play()
        }
    }
}

// MARK: - 列表页

struct ContentView: View {
    private enum Route: Hashable {
        case edit(Note)
        case create(Note)
    }

    @Environment(\.modelContext) private var context
    @Query(sort: \Note.updatedAt, order: .reverse) private var notes: [Note]
    @State private var path: [Route] = []
    @State private var searchText = ""
    @State private var deletedDraft: DeletedDraft?
    @State private var undoTimer: Task<Void, Never>?
    @AppStorage(GlassStyle.storageKey) private var glassOpacity: Double = GlassStyle.defaultOpacity
    @State private var showOpacityPanel = false
    @State private var openSwipeNote: PersistentIdentifier?

    private struct DeletedDraft: Identifiable {
        let id = UUID()
        let title: String
        let content: String
        let createdAt: Date
        let updatedAt: Date
        let isPinned: Bool
    }

    private var keyword: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool { !keyword.isEmpty }

    /// 置顶优先，其余按 updatedAt 倒序；搜索同时匹配标题和正文。
    private var visibleNotes: [Note] {
        notes
            .filter {
                !isSearching
                    || $0.title.localizedCaseInsensitiveContains(keyword)
                    || $0.content.localizedCaseInsensitiveContains(keyword)
            }
            .sorted {
                if $0.isPinned != $1.isPinned { return $0.isPinned }
                return $0.updatedAt > $1.updatedAt
            }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                header
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)

                if visibleNotes.isEmpty {
                    emptyState
                        .listRowInsets(EdgeInsets(top: 20, leading: 24, bottom: 40, trailing: 24))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(visibleNotes) { note in
                        SwipeableNoteRow(
                            note: note,
                            openRow: $openSwipeNote,
                            onTap: { path.append(.edit(note)) },
                            onTogglePin: { togglePin(note) },
                            onDelete: { delete(note) }
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }

                // 给底部悬浮按钮留出滚动空间
                Color.clear
                    .frame(height: 72)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(LeafBackground())
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .overlay(alignment: .bottomTrailing) { newButton }
            .overlay(alignment: .bottom) {
                if deletedDraft != nil {
                    undoBanner
                        .padding(.horizontal, 20)
                        .padding(.bottom, 88)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .edit(let note):
                    NoteEditorView(note: note, isNew: false)
                case .create(let note):
                    NoteEditorView(note: note, isNew: true)
                }
            }
        }
    }

    // MARK: 头部（作为 List 行）

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color.brand)
                        .frame(width: 6, height: 6)
                    Text(todayLabel())
                        .font(.system(size: 12.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(Color.inkSoft)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .glassCapsule(shadowOpacity: 0.06, shadowY: 4)

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        showOpacityPanel.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.brand)
                            .frame(width: 34, height: 34)
                            .glassCapsule(shadowOpacity: 0.06, shadowY: 4)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("调节玻璃透明度")
                    .popover(isPresented: $showOpacityPanel, arrowEdge: .top) {
                        opacityPanel
                    }

                    Image(systemName: "leaf.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 34, height: 34)
                        .glassCapsule(shadowOpacity: 0.06, shadowY: 4)
                }
            }
            .padding(.top, 4)

            HStack(alignment: .bottom) {
                HStack(spacing: 0) {
                    Text("拾绿")
                    Text("。").foregroundStyle(Color.brand)
                }
                .font(.system(size: 42, weight: .bold, design: .serif))
                .foregroundStyle(Color.ink)
                .tracking(1.2)

                Spacer()

                Text("SHILU")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(2.6)
                    .foregroundStyle(Color.brand)
                    .padding(.bottom, 11)
            }
            .padding(.top, 6)

            Text("把今天的灵感，轻轻收好。")
                .font(.system(size: 13.5, weight: .medium))
                .tracking(0.8)
                .foregroundStyle(Color.muted)
                .padding(.top, 2)

            searchField
                .padding(.top, 16)
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.muted)

            TextField(
                "",
                text: $searchText,
                prompt: Text("搜索笔记、灵感或清单").foregroundStyle(Color.white.opacity(0.55))
            )
                .textFieldStyle(.plain)
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(Color.ink)
                .tint(Color.lime)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                #endif

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .glassPanel(cornerRadius: 16, shadowOpacity: 0.07)
    }

    // MARK: 透明度调节面板

    private var opacityPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.brand)
                Text("玻璃透明度")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Spacer(minLength: 8)
                Text("\(Int((glassOpacity * 100).rounded()))%")
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.brand)
            }

            Slider(value: $glassOpacity, in: GlassStyle.range)
                .tint(Color.brand)
                .accessibilityLabel("玻璃透明度")

            HStack(spacing: 8) {
                Text("更通透")
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        glassOpacity = GlassStyle.defaultOpacity
                    }
                } label: {
                    Text("恢复默认")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Color.white.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                Text("更厚实")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.muted)
        }
        .padding(16)
        .frame(width: 268)
        .glassPanel(cornerRadius: 20, shadowOpacity: 0.16, shadowY: 8)
        .presentationBackground(.clear)
        #if os(iOS)
        .presentationCompactAdaptation(.popover)
        #endif
    }

    // MARK: 空状态

    private var emptyState: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(Color.brand.opacity(0.18))
                    .frame(width: 108, height: 108)
                Circle()
                    .fill(Color.sage.opacity(0.16))
                    .frame(width: 66, height: 66)
                    .offset(x: 34, y: -30)
                Image(systemName: isSearching ? "magnifyingglass" : "leaf.fill")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(Color.lime)
                    .rotationEffect(.degrees(isSearching ? 0 : -14))
            }
            .padding(.bottom, 20)

            Text(isSearching ? "没有找到相关笔记" : "还没有笔记")
                .font(.system(size: 23, weight: .bold, design: .serif))
                .foregroundStyle(Color.ink)

            Text(
                isSearching
                    ? "换个关键词试试，\n或者清除搜索看看全部笔记。"
                    : "把今天的灵感，轻轻收好。\n写下第一条，让绿色慢慢长出来。"
            )
            .font(.system(size: 13.5))
            .lineSpacing(5)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.muted)
            .padding(.top, 10)

            Button {
                if isSearching {
                    searchText = ""
                } else {
                    createNote()
                }
            } label: {
                Label(
                    isSearching ? "清除搜索" : "写第一条笔记",
                    systemImage: isSearching ? "xmark" : "plus"
                )
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 22)
                .frame(height: 46)
                .glassCapsule(
                    tint: Color.brand,
                    shadowOpacity: 0.14,
                    shadowY: 7,
                    strokeAccent: Color.lime
                )
            }
            .buttonStyle(.plain)
            .padding(.top, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 34)
        .padding(.bottom, 20)
    }

    // MARK: 新建按钮

    private var newButton: some View {
        Button(action: createNote) {
            HStack(spacing: 9) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.deep)
                    .frame(width: 36, height: 36)
                    .background(Color.lime.opacity(0.95), in: Circle())

                Text("新建笔记")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.ink)
            }
            .padding(.leading, 8)
            .padding(.trailing, 18)
            .frame(height: 52)
            .glassCapsule(shadowOpacity: 0.22, shadowY: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("新建笔记")
        .padding(.trailing, 20)
        .padding(.bottom, 20)
    }

    // MARK: 撤销删除提示条

    private var undoBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.brand)
            Text("已删除")
                .font(.system(size: 13.5, weight: .semibold))

            Spacer(minLength: 0)

            Button {
                undoDelete()
            } label: {
                Text("撤销")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.deep)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Color.lime.opacity(0.92), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Color.ink)
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .frame(height: 48)
        .glassCapsule(shadowOpacity: 0.20, shadowY: 8)
    }

    // MARK: 操作

    private func createNote() {
        let note = Note()
        context.insert(note)
        try? context.save()
        searchText = ""
        path.append(.create(note))
    }

    private func togglePin(_ note: Note) {
        withAnimation(.easeInOut(duration: 0.22)) {
            note.isPinned.toggle()
            note.updatedAt = .now
        }
        try? context.save()
    }

    private func delete(_ note: Note) {
        let draft = DeletedDraft(
            title: note.title,
            content: note.content,
            createdAt: note.createdAt,
            updatedAt: note.updatedAt,
            isPinned: note.isPinned
        )
        withAnimation(.easeInOut(duration: 0.22)) {
            context.delete(note)
            deletedDraft = draft
        }
        try? context.save()

        undoTimer?.cancel()
        undoTimer = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                if deletedDraft?.id == draft.id {
                    deletedDraft = nil
                }
            }
        }
    }

    private func undoDelete() {
        guard let draft = deletedDraft else { return }
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { deletedDraft = nil; return }
        undoTimer?.cancel()
        undoTimer = nil

        let restored = Note(title: draft.title, content: draft.content)
        restored.createdAt = draft.createdAt
        restored.updatedAt = draft.updatedAt
        restored.isPinned = draft.isPinned
        context.insert(restored)
        try? context.save()

        withAnimation(.easeInOut(duration: 0.22)) {
            deletedDraft = nil
        }
    }
}

// MARK: - 毛玻璃滑动按钮 & 自定义滑动行

/// 露出的操作按钮：与卡片同圆角、同高度的毛玻璃圆角卡片，透明度跟随全局滑杆。
private struct SwipeGlassButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let isDeepTint: Bool
    let action: () -> Void

    /// 滑动按钮底色为浅绿/深绿玻璃，统一用浅色字保证在深色背景上的对比。
    private var foreground: Color {
        guard isDeepTint else { return Color.ink }
        return Color.white
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassPanel(
                cornerRadius: 24,
                tint: tint,
                shadowOpacity: 0.12,
                shadowY: 4
            )
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// 自定义滑动行：只支持左滑，卡片左移，右侧露出置顶与删除两个毛玻璃按钮。
/// 右滑不移动（已滑开时右滑收回）；iOS 用 DragGesture；macOS 额外用 TrackpadSwipeCatcher 接管触控板水平双指滑动。
private struct SwipeableNoteRow: View {
    private enum DragAxis { case horizontal, vertical }

    private let actionWidth: CGFloat = 60
    private let buttonGap: CGFloat = 8
    private let cardGap: CGFloat = 12
    /// 两张按钮 + 按钮间距 + 卡片与按钮间距
    private var reveal: CGFloat { actionWidth * 2 + buttonGap + cardGap }

    let note: Note
    @Binding var openRow: PersistentIdentifier?
    let onTap: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var offset: CGFloat = 0
    @State private var isOpen = false
    @State private var dragAxis: DragAxis?
    @State private var dragStartOffset: CGFloat = 0
    @State private var isDeleting = false

    private var rowID: PersistentIdentifier { note.persistentModelID }

    /// 按钮随卡片左移逐步显现。
    private var revealProgress: CGFloat {
        min(max(-offset / reveal, 0), 1)
    }

    var body: some View {
        NoteCard(note: note)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onTapGesture {
                if isOpen {
                    closeRow()
                } else if !isDeleting {
                    onTap()
                }
            }
            .offset(x: offset)
            .background {
                buttonsLayer
            }
            .simultaneousGesture(dragGesture)
            .overlay {
                #if os(macOS)
                TrackpadSwipeCatcher(
                    onBegan: {
                        guard !isDeleting else { return }
                        dragAxis = .horizontal
                        dragStartOffset = offset
                        openRow = rowID
                    },
                    onChanged: { delta in
                        guard dragAxis == .horizontal, !isDeleting else { return }
                        offset = draggedOffset(start: dragStartOffset, translation: delta)
                    },
                    onEnded: { predictedDelta in
                        guard dragAxis == .horizontal, !isDeleting else {
                            dragAxis = nil
                            dragStartOffset = 0
                            return
                        }
                        let start = dragStartOffset
                        dragAxis = nil
                        dragStartOffset = 0
                        settle(predicted: start + predictedDelta)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                #else
                EmptyView()
                #endif
            }
            .onChange(of: openRow) { _, newValue in
                if newValue != rowID, isOpen, dragAxis == nil, !isDeleting {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        offset = 0
                        isOpen = false
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if isOpen { closeRow() } else { onTap() }
            }
    }

    /// 按钮层固定在行内右侧，卡片左移后露出：置顶在左、删除在右。
    private var buttonsLayer: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Spacer(minLength: 0)

                SwipeGlassButton(
                    title: note.isPinned ? "取消置顶" : "置顶",
                    systemImage: note.isPinned ? "pin.slash" : "pin",
                    tint: Color.sage,
                    isDeepTint: false,
                    action: handlePin
                )
                .frame(width: actionWidth, height: geo.size.height)
                .opacity(revealProgress)
                .allowsHitTesting(offset < -1 && !isDeleting)

                Spacer()
                    .frame(width: buttonGap)

                SwipeGlassButton(
                    title: "删除",
                    systemImage: "trash",
                    tint: Color.deep,
                    isDeepTint: true,
                    action: handleDelete
                )
                .frame(width: actionWidth, height: geo.size.height)
                .opacity(revealProgress)
                .allowsHitTesting(offset < -1 && !isDeleting)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .onChanged { value in
                guard !isDeleting else { return }
                if dragAxis == nil {
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > 1 || abs(dy) > 1 else { return }
                    if abs(dx) > abs(dy) * 1.2 {
                        dragAxis = .horizontal
                        dragStartOffset = offset
                        openRow = rowID
                    } else {
                        dragAxis = .vertical
                        return
                    }
                }
                guard dragAxis == .horizontal else { return }
                offset = draggedOffset(start: dragStartOffset, translation: value.translation.width)
            }
            .onEnded { value in
                guard dragAxis == .horizontal else {
                    dragAxis = nil
                    dragStartOffset = 0
                    return
                }
                let start = dragStartOffset
                let rawFinal = start + value.translation.width
                let predicted = start + value.predictedEndTranslation.width
                dragAxis = nil
                dragStartOffset = 0
                guard !isDeleting else { return }

                // 保留左滑到底直接删除（原 allowsFullSwipe）。
                if rawFinal < -reveal * 1.75 {
                    triggerFullDelete()
                    return
                }
                settle(predicted: predicted)
            }
    }

    /// 只允许向左拖动：右滑不产生位移；超过露出宽度后加阻尼。
    private func draggedOffset(start: CGFloat, translation: CGFloat) -> CGFloat {
        let raw = start + translation
        if raw > 0 { return 0 }
        if raw < -reveal {
            return -reveal + (raw + reveal) * 0.18
        }
        return raw
    }

    private func settle(predicted: CGFloat) {
        if predicted < -reveal * 0.5 {
            isOpen = true
            openRow = rowID
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                offset = -reveal
            }
        } else {
            closeRow()
        }
    }

    private func closeRow() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            offset = 0
            isOpen = false
        }
        if openRow == rowID {
            openRow = nil
        }
    }

    private func handlePin() {
        closeRow()
        onTogglePin()
    }

    private func handleDelete() {
        closeRow()
        onDelete()
    }

    private func triggerFullDelete() {
        isDeleting = true
        isOpen = false
        if openRow == rowID { openRow = nil }
        withAnimation(.easeIn(duration: 0.16)) {
            offset = -520
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            onDelete()
        }
    }
}

#if os(macOS)
/// macOS 触控板双指水平滑动：只接管水平 scrollWheel，竖向滚动继续交给外层 List。
private struct TrackpadSwipeCatcher: NSViewRepresentable {
    var onBegan: () -> Void
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat) -> Void

    func makeNSView(context: Context) -> SwipeWheelView {
        let view = SwipeWheelView()
        view.onBegan = onBegan
        view.onChanged = onChanged
        view.onEnded = onEnded
        return view
    }

    func updateNSView(_ nsView: SwipeWheelView, context: Context) {
        nsView.onBegan = onBegan
        nsView.onChanged = onChanged
        nsView.onEnded = onEnded
    }

    final class SwipeWheelView: NSView {
        private enum Axis { case horizontal, vertical }

        var onBegan: (() -> Void)?
        var onChanged: ((CGFloat) -> Void)?
        var onEnded: ((CGFloat) -> Void)?

        private var axis: Axis?
        private var accumulated: CGFloat = 0
        private var lastDelta: CGFloat = 0
        private var endTimer: Timer?

        /// 仅拦截滚轮事件，鼠标点击/拖拽穿透给 SwiftUI 卡片。
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, event.type == .scrollWheel else { return nil }
            return super.hitTest(point)
        }

        override func scrollWheel(with event: NSEvent) {
            // 惯性阶段：水平惯性直接吞掉，竖向惯性继续给列表。
            if !event.momentumPhase.isEmpty {
                if axis == .horizontal { return }
                nextResponder?.scrollWheel(with: event)
                return
            }

            if event.phase.contains(.began) {
                resetGesture()
            }

            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 8
            // macOS 的 scrollingDeltaX 符号与 SwiftUI DragGesture 相反：
            // 自然滚动开关只改变 isDirectionInvertedFromDevice，先用 physicalSign 抵消它，
            // 得到与系统设置无关的原始物理方向，再取反统一成 SwiftUI 的位移方向：
            // 双指向左滑 -> dx 为负 -> 卡片左移露出右侧按钮（与 iOS 左滑一致）；
            // 双指向右滑 -> dx 为正 -> 卡片收回。iOS 的 DragGesture 不受此影响。
            let physicalSign: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
            let dx = -event.scrollingDeltaX * scale * physicalSign
            let dy = event.scrollingDeltaY * scale * physicalSign

            if axis == nil {
                guard abs(dx) > 0.05 || abs(dy) > 0.05 else { return }
                if abs(dx) > abs(dy) * 1.2 {
                    axis = .horizontal
                    accumulated = 0
                    lastDelta = 0
                    onBegan?()
                } else {
                    axis = .vertical
                    nextResponder?.scrollWheel(with: event)
                    return
                }
            }

            guard axis == .horizontal else {
                nextResponder?.scrollWheel(with: event)
                return
            }

            accumulated += dx
            lastDelta = dx
            onChanged?(accumulated)

            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                finishGesture()
            } else if event.phase.isEmpty {
                // 鼠标滚轮没有 phase，用短延时判定结束。
                endTimer?.invalidate()
                endTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
                    self?.finishGesture()
                }
            }
        }

        private func finishGesture() {
            endTimer?.invalidate()
            endTimer = nil
            let predicted = accumulated + lastDelta * 4
            let callback = onEnded
            resetGesture()
            callback?(predicted)
        }

        private func resetGesture() {
            axis = nil
            accumulated = 0
            lastDelta = 0
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                endTimer?.invalidate()
                endTimer = nil
            }
        }
    }
}
#endif

// MARK: - 笔记卡片

private struct NoteCard: View {
    let note: Note

    private var hasTitle: Bool {
        !note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var displayTitle: String {
        hasTitle ? note.title.trimmingCharacters(in: .whitespacesAndNewlines) : "无标题笔记"
    }

    private var preview: String {
        note.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                if note.isPinned {
                    HStack(spacing: 4) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("置顶")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color.deep)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(Color.lime, in: Capsule())
                }

                Spacer(minLength: 0)

                Text(relativeTime(note.updatedAt))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.muted)
            }

            Text(displayTitle)
                .font(.system(size: 20, weight: .bold, design: .serif))
                .foregroundStyle(hasTitle ? Color.ink : Color.muted)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !preview.isEmpty {
                Text(preview)
                    .font(.system(size: 14))
                    .lineSpacing(4)
                    .foregroundStyle(Color.inkSoft)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(
            cornerRadius: 24,
            tint: note.isPinned ? Color.lime : Color.white,
            shadowOpacity: 0.10,
            strokeAccent: note.isPinned ? Color.sage : nil
        )
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

// MARK: - 编辑页

private struct NoteEditorView: View {
    @Bindable var note: Note
    let isNew: Bool
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    private var isBlank: Bool {
        note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var shareText: String {
        let trimmedTitle = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedTitle.isEmpty ? "无标题笔记" : trimmedTitle
        let body = note.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? title : "\(title)\n\n\(body)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(relativeTime(note.updatedAt))
                    Spacer()
                    Text("\(note.content.count) 字")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.muted)
                .padding(.bottom, 18)

                TextField(
                    "",
                    text: $note.title,
                    prompt: Text("无标题笔记").foregroundStyle(Color.white.opacity(0.5)),
                    axis: .vertical
                )
                    .textFieldStyle(.plain)
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(Color.ink)
                    .tint(Color.lime)
                    .lineLimit(1...3)

                HStack(spacing: 10) {
                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: 1)
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.sage)
                }
                .padding(.vertical, 16)

                TextField(
                    "",
                    text: $note.content,
                    prompt: Text("从一个念头开始…").foregroundStyle(Color.white.opacity(0.5)),
                    axis: .vertical
                )
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .lineSpacing(7)
                    .foregroundStyle(Color.inkSoft)
                    .tint(Color.lime)
                    .lineLimit(10...60)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
            .glassPanel(cornerRadius: 28, tint: Color.white, shadowOpacity: 0.10)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 48)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("正文 \(note.content.count) 字")
                Spacer()
                Image(systemName: "leaf.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.sage)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.muted)
            .padding(.horizontal, 20)
            .frame(height: 38)
            .glassCapsule(shadowOpacity: 0.12, shadowY: 6)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .background(LeafBackground())
        .navigationTitle(isNew ? "新建笔记" : "编辑笔记")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .confirmationAction) {
                ShareLink(item: shareText) {
                    Label("分享", systemImage: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                }
                .tint(Color.brand)

                Button("完成") { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .tint(Color.brand)
            }
        }
        .onChange(of: note.title) { _, _ in autosave() }
        .onChange(of: note.content) { _, _ in autosave() }
        .onDisappear(perform: finish)
    }

    /// 每次输入立即落盘并刷新更新时间。
    private func autosave() {
        note.updatedAt = .now
        try? context.save()
    }

    /// 新建后什么都没写就返回：不留下空笔记。
    private func finish() {
        guard isNew, isBlank else { return }
        context.delete(note)
        try? context.save()
    }
}

// MARK: - 文案与时间

private func todayLabel() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "M月d日 · EEEE"
    return formatter.string(from: Date())
}

private func relativeTime(_ date: Date) -> String {
    let calendar = Calendar.current
    let now = Date()
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")

    if calendar.isDate(date, inSameDayAs: now) {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return "刚刚" }
        if minutes < 60 { return "\(minutes) 分钟前" }
        formatter.dateFormat = "HH:mm"
        return "今天 \(formatter.string(from: date))"
    }
    if calendar.isDateInYesterday(date) {
        formatter.dateFormat = "HH:mm"
        return "昨天 \(formatter.string(from: date))"
    }
    formatter.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year)
        ? "M月d日"
        : "yyyy年M月d日"
    return formatter.string(from: date)
}

// MARK: - Preview

#Preview {
    let container = try! ModelContainer(
        for: Note.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    let context = container.mainContext

    let pinned = Note(
        title: "雨后的散步",
        content: "雨停后的空气有青草味，梧桐叶把路灯剪成许多小块，落在湿漉漉的人行道上。"
    )
    pinned.isPinned = true

    let list = Note(
        title: "周末清单",
        content: "去花市买一盆薄荷\n把阳台的旧书整理好\n傍晚沿河走一走"
    )
    list.updatedAt = Date().addingTimeInterval(-3600)

    let reading = Note(
        title: "读《人间草木》",
        content: "如果你来访我，我不在，请和我门外的花坐一会儿。"
    )
    reading.updatedAt = Date().addingTimeInterval(-86_400)

    [pinned, list, reading].forEach(context.insert)
    try? context.save()

    return ContentView()
        .modelContainer(container)
}
