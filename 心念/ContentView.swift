import SwiftUI
import Combine

// MARK: - Models

struct Persona: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var relation: String
    var themeColor: Color
    var memories: [String]
    var icon: String // SFSymbol for demo
}

struct Message: Identifiable, Equatable {
    let id = UUID()
    let content: String
    let isUser: Bool
    let timestamp: Date
    let memoryReference: String?
}

// MARK: - ViewModels

@MainActor
class SoulEngine: ObservableObject {
    @Published var messages: [Message] = []
    @Published var isTyping: Bool = false
    
    private var currentPersona: Persona
    private let openAIClient: OpenAIClient?
    private let configurationErrorMessage: String?
    
    init(persona: Persona) {
        self.currentPersona = persona
        var client: OpenAIClient?
        var configError: String?
        
        do {
            client = try OpenAIClient()
            print("✅ OpenAI 客户端初始化成功")
        } catch {
            configError = error.localizedDescription
            print("❌ OpenAI 客户端初始化失败: \(error.localizedDescription)")
        }
        
        self.openAIClient = client
        self.configurationErrorMessage = configError

        // 更有诗意的开场白
        let intro = "时光倒流... 我是 \(persona.name)。那些旧时光，你想聊点什么？"
        self.messages.append(Message(content: intro, isUser: false, timestamp: Date(), memoryReference: nil))
    }
    
    func sendMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        let userMsg = Message(content: trimmed, isUser: true, timestamp: Date(), memoryReference: nil)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            messages.append(userMsg)
        }
        
        isTyping = true
        
        guard let client = openAIClient else {
            handleConfigurationIssue()
            return
        }
        
        let history = messages
        
        Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await client.generateReply(for: self.currentPersona, history: history)
                await MainActor.run {
                    self.appendAssistantMessage(reply)
                }
            } catch {
                await MainActor.run {
                    self.handleNetworkFailure(error)
                }
            }
        }
    }
    
    private func appendAssistantMessage(_ content: String) {
        isTyping = false
        let memoryFragment = currentPersona.memories.randomElement()
        let aiMsg = Message(content: content, isUser: false, timestamp: Date(), memoryReference: memoryFragment)
        
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
            self.messages.append(aiMsg)
        }
    }
    
    private func handleConfigurationIssue() {
        isTyping = false
        let fallback = configurationErrorMessage ?? "OpenAI 配置不完整，请在 AppSecrets.plist 中填入有效密钥。"
        let message = Message(content: fallback, isUser: false, timestamp: Date(), memoryReference: "系统提示")
        
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
            messages.append(message)
        }
    }
    
    private func handleNetworkFailure(_ error: Error) {
        isTyping = false
        
        // 打印详细错误信息到控制台，便于调试
        print("⚠️ OpenAI API 错误: \(error)")
        if let urlError = error as? URLError {
            print("   URL错误代码: \(urlError.code.rawValue)")
            print("   错误描述: \(urlError.localizedDescription)")
        }
        
        var errorMessage = error.localizedDescription
        if let openAIError = error as? OpenAIClientError {
            errorMessage = openAIError.localizedDescription ?? errorMessage
        } else if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                errorMessage = "网络连接失败，请检查您的网络连接"
            case .timedOut:
                errorMessage = "请求超时，请稍后重试"
            case .cannotConnectToHost:
                errorMessage = "无法连接到服务器，请检查网络"
            default:
                errorMessage = "网络错误：\(urlError.localizedDescription)"
            }
        }
        
        let fallback = "意识连接暂时中断：\(errorMessage)"
        let message = Message(content: fallback, isUser: false, timestamp: Date(), memoryReference: "系统提示")
        
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
            self.messages.append(message)
        }
    }
}

// MARK: - Design System Components

// 动态弥散背景
struct AmbientBackground: View {
    @State private var animate = false
    
    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.1).ignoresSafeArea() // 深空灰底色
            
            // 动态光斑 1
            Circle()
                .fill(Color.blue.opacity(0.3))
                .frame(width: 300, height: 300)
                .blur(radius: 60)
                .offset(x: animate ? -100 : 100, y: animate ? -150 : -50)
            
            // 动态光斑 2
            Circle()
                .fill(Color.purple.opacity(0.2))
                .frame(width: 400, height: 400)
                .blur(radius: 80)
                .offset(x: animate ? 150 : -50, y: animate ? 200 : 100)
            
            // 动态光斑 3
            Circle()
                .fill(Color.orange.opacity(0.15))
                .frame(width: 200, height: 200)
                .blur(radius: 50)
                .offset(x: animate ? -150 : 50, y: animate ? 100 : 250)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 10).repeatForever(autoreverses: true)) {
                animate.toggle()
            }
        }
        .ignoresSafeArea()
    }
}

// 毛玻璃卡片样式
struct GlassCard<Content: View>: View {
    var content: Content
    
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        content
            .background(.ultraThinMaterial) // 使用系统材质
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.3), .white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .cornerRadius(24)
            .shadow(color: Color.black.opacity(0.2), radius: 10, x: 0, y: 5)
    }
}

// MARK: - Main Views

struct MainView: View {
    @State private var personas: [Persona] = [
        Persona(name: "姥姥", relation: "至亲", themeColor: .orange, memories: ["桂花树下的摇椅", "除夕夜的饺子"], icon: "figure.stand"),
        Persona(name: "阿杰", relation: "挚友", themeColor: .blue, memories: ["午夜的吉他声", "毕业旅行的海边"], icon: "music.note")
    ]
    @State private var showCreateSheet = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        // Header Area
                        VStack(alignment: .leading, spacing: 8) {
                            Text("SoulKeep")
                                .font(.system(size: 36, weight: .heavy, design: .serif))
                                .foregroundStyle(
                                    LinearGradient(colors: [.white, .white.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                                )
                            
                            Text("让爱与记忆，跨越时间")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.6))
                                .tracking(2) // 字间距增加，显得更高级
                        }
                        .padding(.top, 40)
                        .padding(.horizontal)
                        
                        // Grid
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
                            ForEach(personas) { persona in
                                NavigationLink(value: persona) {
                                    PersonaCard(persona: persona)
                                }
                                .buttonStyle(ScaleButtonStyle()) // 添加点击缩放效果
                            }
                            
                            // Add Button
                            Button(action: { showCreateSheet = true }) {
                                AddNewCard()
                            }
                            .buttonStyle(ScaleButtonStyle())
                        }
                        .padding(.horizontal)
                    }
                    .padding(.bottom, 50)
                }
            }
            .navigationDestination(for: Persona.self) { persona in
                ChatInterfaceView(persona: persona)
            }
            .sheet(isPresented: $showCreateSheet) {
                CreatePersonaView(isPresented: $showCreateSheet) { newPersona in
                    personas.append(newPersona)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct PersonaCard: View {
    let persona: Persona
    
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 15) {
                ZStack {
                    Circle()
                        .fill(persona.themeColor.opacity(0.2))
                        .frame(width: 50, height: 50)
                    Image(systemName: persona.icon)
                        .font(.system(size: 24))
                        .foregroundColor(persona.themeColor)
                }
                
                Spacer()
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(persona.name)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    Text(persona.relation)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.5))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(8)
                }
            }
            .padding(20)
            .frame(height: 180)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct AddNewCard: View {
    var body: some View {
        GlassCard {
            VStack {
                Image(systemName: "plus")
                    .font(.system(size: 30, weight: .light))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(width: 60, height: 60)
                    .background(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                
                Text("唤醒记忆")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
                    .padding(.top, 10)
            }
            .frame(height: 180)
            .frame(maxWidth: .infinity)
        }
    }
}

// 点击动画样式
struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct ChatInterfaceView: View {
    let persona: Persona
    @StateObject private var engine: SoulEngine
    @State private var inputText = ""
    @FocusState private var isFocused: Bool
    
    init(persona: Persona) {
        self.persona = persona
        _engine = StateObject(wrappedValue: SoulEngine(persona: persona))
    }
    
    var body: some View {
        ZStack {
            // 背景
            AmbientBackground()
            
            VStack(spacing: 0) {
                // Header
                ZStack(alignment: .bottom) {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .ignoresSafeArea()
                    
                    HStack {
                        VStack(alignment: .leading) {
                            Text(persona.name)
                                .font(.title3)
                                .bold()
                                .foregroundColor(.white)
                            
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 6, height: 6)
                                    .shadow(color: .green, radius: 4) // 呼吸灯效果
                                Text("意识连接中")
                                    .font(.caption2)
                                    .foregroundColor(.white.opacity(0.6))
                            }
                        }
                        Spacer()
                        
                        // 模拟声波图标
                        HStack(spacing: 3) {
                            ForEach(0..<4) { index in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.white.opacity(0.8))
                                    .frame(width: 3, height: 15)
                                    .offset(y: index % 2 == 0 ? -2 : 2)
                            }
                        }
                        .padding(10)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 15)
                }
                .frame(height: 110)
                
                // Chat Area
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 24) { // 增加间距
                            ForEach(engine.messages) { msg in
                                MessageBubble(message: msg, themeColor: persona.themeColor)
                                    .id(msg.id)
                            }
                            
                            if engine.isTyping {
                                TypingIndicator()
                                    .padding(.leading)
                                    .transition(.opacity)
                            }
                            
                            Color.clear.frame(height: 20) // Bottom padding
                        }
                        .padding()
                    }
                    .onChange(of: engine.messages.count) {
                        if let last = engine.messages.last {
                            withAnimation {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
                
                // Input Area
                VStack(spacing: 0) {
                    Divider().background(Color.white.opacity(0.1))
                    HStack(alignment: .bottom, spacing: 12) {
                        TextField("", text: $inputText, prompt: Text("与 \(persona.name) 倾诉...").foregroundColor(.white.opacity(0.3)))
                            .padding(12)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(20)
                            .foregroundColor(.white)
                            .focused($isFocused)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20)
                                    .stroke(Color.white.opacity(0.1), lineWidth: 0.5)
                            )
                        
                        Button(action: {
                            if !inputText.isEmpty {
                                engine.sendMessage(inputText)
                                inputText = ""
                            }
                        }) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(.black)
                                .padding(10)
                                .background(inputText.isEmpty ? Color.gray.opacity(0.5) : Color.white)
                                .clipShape(Circle())
                        }
                        .disabled(inputText.isEmpty)
                    }
                    .padding()
                    .background(.ultraThinMaterial) // 底部也是毛玻璃
                }
            }
        }
        #if os(iOS)
        .navigationBarHidden(true)
        #endif
    }
}

struct MessageBubble: View {
    let message: Message
    let themeColor: Color
    
    var body: some View {
        VStack(alignment: message.isUser ? .trailing : .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                if message.isUser { Spacer() }
                
                // 消息气泡
                Text(message.content)
                    .font(.system(size: 16, design: .rounded))
                    .lineSpacing(4)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(
                        message.isUser
                        ? LinearGradient(colors: [Color(white: 0.25), Color(white: 0.15)], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(colors: [themeColor.opacity(0.3), themeColor.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .foregroundColor(.white)
                    // 更有机的形状
                    .cornerRadius(20, corners: message.isUser ? [.topLeft, .topRight, .bottomLeft] : [.topLeft, .topRight, .bottomRight])
                    .overlay(
                        RoundedCorner(radius: 20, corners: message.isUser ? [.topLeft, .topRight, .bottomLeft].reduce(RoundedCorner.CornerSet([])) { $0.union($1) } : [.topLeft, .topRight, .bottomRight].reduce(RoundedCorner.CornerSet([])) { $0.union($1) })
                            .stroke(Color.white.opacity(0.1), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)
                
                if !message.isUser { Spacer() }
            }
            
            // 记忆来源标签
            if !message.isUser, let ref = message.memoryReference {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10))
                    Text("回响自: \(ref)")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundColor(themeColor.opacity(0.8))
                .padding(.leading, 8)
                .transition(.opacity)
            }
        }
    }
}

struct TypingIndicator: View {
    @State private var isAnimating = false
    
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Color.white.opacity(0.5))
                    .frame(width: 6, height: 6)
                    .scaleEffect(isAnimating ? 1 : 0.5)
                    .animation(
                        .easeInOut(duration: 0.6)
                        .repeatForever()
                        .delay(Double(index) * 0.2),
                        value: isAnimating
                    )
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.05))
        .cornerRadius(16)
        .onAppear { isAnimating = true }
    }
}

// MARK: - Helper Shapes
struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: CornerSet
    
    struct CornerSet: OptionSet {
        let rawValue: Int
        
        static let topLeft = CornerSet(rawValue: 1 << 0)
        static let topRight = CornerSet(rawValue: 1 << 1)
        static let bottomLeft = CornerSet(rawValue: 1 << 2)
        static let bottomRight = CornerSet(rawValue: 1 << 3)
        
        static let allCorners: CornerSet = [.topLeft, .topRight, .bottomLeft, .bottomRight]
    }
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let topLeft = corners.contains(.topLeft)
        let topRight = corners.contains(.topRight)
        let bottomLeft = corners.contains(.bottomLeft)
        let bottomRight = corners.contains(.bottomRight)
        
        let topLeftRadius = topLeft ? radius : 0
        let topRightRadius = topRight ? radius : 0
        let bottomLeftRadius = bottomLeft ? radius : 0
        let bottomRightRadius = bottomRight ? radius : 0
        
        path.move(to: CGPoint(x: rect.minX + topLeftRadius, y: rect.minY))
        
        if topRight {
            path.addLine(to: CGPoint(x: rect.maxX - topRightRadius, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + topRightRadius),
                            control: CGPoint(x: rect.maxX, y: rect.minY))
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
        
        if bottomRight {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRightRadius))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - bottomRightRadius, y: rect.maxY),
                            control: CGPoint(x: rect.maxX, y: rect.maxY))
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
        
        if bottomLeft {
            path.addLine(to: CGPoint(x: rect.minX + bottomLeftRadius, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - bottomLeftRadius),
                            control: CGPoint(x: rect.minX, y: rect.maxY))
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        
        if topLeft {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topLeftRadius))
            path.addQuadCurve(to: CGPoint(x: rect.minX + topLeftRadius, y: rect.minY),
                            control: CGPoint(x: rect.minX, y: rect.minY))
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        }
        
        path.closeSubpath()
        return path
    }
}

extension View {
    func cornerRadius(_ radius: CGFloat, corners: [RoundedCorner.CornerSet]) -> some View {
        let cornerSet = corners.reduce(RoundedCorner.CornerSet([])) { $0.union($1) }
        return clipShape(RoundedCorner(radius: radius, corners: cornerSet))
    }
}

// MARK: - Creation Flow
struct CreatePersonaView: View {
    @Binding var isPresented: Bool
    var onSave: (Persona) -> Void
    
    @State private var name = ""
    @State private var relation = ""
    @State private var step = 0
    
    var body: some View {
        ZStack {
            AmbientBackground()
            
            VStack(spacing: 40) {
                Spacer()
                
                // 动态切换内容
                VStack(spacing: 20) {
                    if step == 0 {
                        Image(systemName: "person.fill.viewfinder")
                            .font(.system(size: 60))
                            .foregroundColor(.white.opacity(0.8))
                            .padding()
                            .background(Circle().fill(Color.white.opacity(0.1)))
                        
                        Text("我们要唤醒谁？")
                            .font(.title2)
                            .fontWeight(.medium)
                            .foregroundColor(.white)
                        
                        VStack(spacing: 15) {
                            CustomTextField(icon: "person", placeholder: "名字", text: $name)
                            CustomTextField(icon: "heart", placeholder: "关系 (如: 爷爷)", text: $relation)
                        }
                        .padding(.horizontal, 30)
                        
                    } else {
                        Image(systemName: "memories")
                            .font(.system(size: 60))
                            .foregroundColor(.purple.opacity(0.8))
                            .padding()
                            .background(Circle().fill(Color.purple.opacity(0.1)))
                        
                        Text("注入灵魂碎片")
                            .font(.title2)
                            .fontWeight(.medium)
                            .foregroundColor(.white)
                        
                        Text("上传聊天记录、语音或照片。\n我们将从这些碎片中重构他/她的语气。")
                            .font(.body)
                            .multilineTextAlignment(.center)
                            .foregroundColor(.white.opacity(0.6))
                            .padding(.horizontal)
                        
                        Button {
                            // Upload logic
                        } label: {
                            HStack {
                                Image(systemName: "icloud.and.arrow.up")
                                Text("导入 iCloud 数据 (模拟)")
                            }
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(Color.white.opacity(0.1))
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.2), lineWidth: 1))
                        }
                        .padding(.horizontal, 30)
                    }
                }
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                
                Spacer()
                
                // Button
                Button(action: {
                    withAnimation {
                        if step == 0 {
                            step += 1
                        } else {
                            let new = Persona(name: name, relation: relation, themeColor: .purple, memories: ["新导入"], icon: "sparkles")
                            onSave(new)
                            isPresented = false
                        }
                    }
                }) {
                    Text(step == 0 ? "继续" : "完成唤醒")
                        .font(.headline)
                        .foregroundColor(.black)
                        .frame(height: 56)
                        .frame(maxWidth: .infinity)
                        .background(Color.white)
                        .cornerRadius(28)
                        .shadow(color: .white.opacity(0.2), radius: 10)
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 20)
                .disabled(name.isEmpty)
                .opacity(name.isEmpty ? 0.5 : 1)
            }
        }
    }
}

struct CustomTextField: View {
    var icon: String
    var placeholder: String
    @Binding var text: String
    
    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(.gray)
                .frame(width: 20)
            TextField("", text: $text, prompt: Text(placeholder).foregroundColor(.gray))
                .foregroundColor(.white)
        }
        .padding()
        .background(Color.black.opacity(0.3))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.1), lineWidth: 1))
    }
}

struct SoulKeepApp_Previews: PreviewProvider {
    static var previews: some View {
        MainView()
    }
}
