import AVFoundation
import SwiftUI

/// The first-launch intro: what the app does, the camera, and the avoid list. Three short screens.
/// Skip is on every screen. Done (or Skip) calls `onFinish`, which closes the intro and goes to Scan.
struct OnboardingView: View {
    /// The same "I'm avoiding..." text the Scan screen edits and saves.
    @Binding var avoidingText: String
    var onFinish: () -> Void

    enum Step: Int, CaseIterable {
        case welcome, camera, avoid
    }

    @State private var step: Step = .welcome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                page
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                    .id(step)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)))
            }
            .scrollDismissesKeyboard(.interactively)
            bottomBar
        }
        .background(Color(.systemBackground).ignoresSafeArea())
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome: OnboardingWelcomePage(headingFocused: $headingFocused)
        case .camera: OnboardingCameraPage(headingFocused: $headingFocused)
        case .avoid: OnboardingAvoidPage(avoidingText: $avoidingText, headingFocused: $headingFocused)
        }
    }

    // MARK: Bars

    private var topBar: some View {
        HStack {
            Text("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.onboardingMuted)
                .accessibilityIdentifier("onboarding.progress")
            Spacer()
            Button("Skip") { onFinish() }
                .font(.body.weight(.semibold))
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Rectangle())
                .accessibilityHint("Closes the intro and opens Scan.")
                .accessibilityIdentifier("onboarding.skip")
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Step.allCases, id: \.self) { s in
                    Circle()
                        .fill(s == step ? Color("AccentFill") : Color(.tertiaryLabel))
                        .frame(width: 8, height: 8)
                }
            }
            .accessibilityHidden(true)

            Button(action: next) {
                Text(primaryTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("AccentFill"))
            .accessibilityIdentifier("onboarding.next")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Next"
        case .camera: "Next"
        case .avoid: "Done"
        }
    }

    private func next() {
        guard let following = Step(rawValue: step.rawValue + 1) else {
            onFinish()
            return
        }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { step = following }
        // Let VoiceOver start at the new screen's heading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { headingFocused = true }
    }
}

// MARK: - Pieces shared by the pages

private struct OnboardingHeading: View {
    let title: String
    let systemImage: String
    var headingFocused: AccessibilityFocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Color("AccentFill"))
                .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(headingFocused)
                .accessibilityIdentifier("onboarding.title")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct OnboardingPoint: View {
    let text: String
    let systemImage: String
    /// Same icon column on every row, so the lines of text start at the same place.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    var body: some View {
        Label {
            Text(TextWrap.withoutOrphan(text)).font(.body).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(Color("AccentFill"))
                .frame(width: iconWidth)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 1. What the app does

private struct OnboardingWelcomePage: View {
    var headingFocused: AccessibilityFocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnboardingHeading(title: "Know what's in your food", systemImage: "text.viewfinder",
                              headingFocused: headingFocused)
            OnboardingPoint(text: "Point your camera at an ingredient list.", systemImage: "camera")
            OnboardingPoint(text: "Get every ingredient in plain words.", systemImage: "text.bubble")

            VStack(alignment: .leading, spacing: 12) {
                Text("Each one gets a color and a word:")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                NeedLevelRow(level: .need, note: "The food is made of it.")
                NeedLevelRow(level: .okay, note: "A helper that does a real job.")
                NeedLevelRow(level: .skip, note: "Only for looks, taste or shelf life.")
            }
        }
    }
}

/// Green / amber / red sample, with the word and icon so color is never the only signal.
private struct NeedLevelRow: View {
    let level: NeedLevel
    let note: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: level.symbolName)
                .font(.title3)
                .foregroundStyle(textColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(level.title).font(.headline).foregroundStyle(textColor)
                Text(note).font(.subheadline).foregroundStyle(.primary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(minHeight: 48)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(level.title): \(note)")
    }

    private var tint: Color {
        switch level {
        case .need: .green
        case .okay: .orange
        case .skip: .red
        }
    }

    /// Dark enough (light mode) or light enough (dark mode) for 4.5:1 on the tinted card.
    private var textColor: Color {
        let dark = scheme == .dark
        switch level {
        case .need: return dark ? Color(red: 0.45, green: 0.85, blue: 0.5) : Color(red: 0.0, green: 0.40, blue: 0.13)
        case .okay: return dark ? Color(red: 1.0, green: 0.75, blue: 0.35) : Color(red: 0.55, green: 0.29, blue: 0.0)
        case .skip: return dark ? Color(red: 1.0, green: 0.6, blue: 0.55) : Color(red: 0.65, green: 0.08, blue: 0.08)
        }
    }
}

// MARK: - 2. Camera

private struct OnboardingCameraPage: View {
    var headingFocused: AccessibilityFocusState<Bool>.Binding
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnboardingHeading(title: "Use your camera", systemImage: "camera.viewfinder",
                              headingFocused: headingFocused)
            Text(TextWrap.withoutOrphan("The camera reads the label for you, so you don't have to type it."))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            OnboardingPoint(text: "Photos stay on your phone.", systemImage: "iphone")
            OnboardingPoint(text: "Only the label text is sent, to explain it.", systemImage: "text.alignleft")
            statusView
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { status = AVCaptureDevice.authorizationStatus(for: .video) }
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch status {
        case .authorized:
            Label("Camera is on. You're all set.", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(Color("AccentFill"))
                .frame(minHeight: 48, alignment: .leading)
                .accessibilityIdentifier("onboarding.camera.on")
        case .denied, .restricted:
            VStack(alignment: .leading, spacing: 12) {
                Text(TextWrap.withoutOrphan("The camera is off for Label Reader. You can still pick a photo or paste the text. To turn the camera on, open Settings."))
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open Settings").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("onboarding.camera.settings")
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                Button(action: requestAccess) {
                    Label("Allow camera", systemImage: "camera.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .tint(Color("AccentFill"))
                .accessibilityHint("Asks iPhone for camera access now.")
                .accessibilityIdentifier("onboarding.camera.allow")
                Text(TextWrap.withoutOrphan("Not now? Tap Next. You can still pick a photo or paste text."))
                    .font(.footnote)
                    .foregroundStyle(Color.onboardingMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func requestAccess() {
        AVCaptureDevice.requestAccess(for: .video) { _ in
            Task { @MainActor in status = AVCaptureDevice.authorizationStatus(for: .video) }
        }
    }
}

// MARK: - 3. Avoid list

private struct OnboardingAvoidPage: View {
    @Binding var avoidingText: String
    var headingFocused: AccessibilityFocusState<Bool>.Binding
    @State private var other = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OnboardingHeading(title: "Anything you're avoiding?", systemImage: "hand.raised",
                              headingFocused: headingFocused)
            Text(TextWrap.withoutOrphan("Tap any that fit. We'll point them out on every label. You can change this later on the Scan tab."))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)

            OnboardingFlowLayout(spacing: 10) {
                ForEach(AvoidListText.presets, id: \.self) { item in
                    AvoidChip(title: item, selected: AvoidListText.contains(avoidingText, item)) {
                        avoidingText = AvoidListText.toggling(item, in: avoidingText)
                    }
                }
                ForEach(AvoidListText.customItems(avoidingText), id: \.self) { item in
                    AvoidChip(title: item, selected: true) {
                        avoidingText = AvoidListText.removing(item, from: avoidingText)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Something else?")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    TextField("e.g. mustard, kiwi", text: $other)
                        .focused($fieldFocused)
                        .submitLabel(.done)
                        .onSubmit(addOther)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 48)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                        .onTapGesture { fieldFocused = true }
                        .accessibilityLabel("Something else you're avoiding")
                        .accessibilityIdentifier("onboarding.avoid.field")
                    Button("Add", action: addOther)
                        .font(.headline)
                        .frame(minWidth: 64, minHeight: 48)
                        .buttonStyle(.bordered)
                        .disabled(other.trimmed.isEmpty)
                        .accessibilityIdentifier("onboarding.avoid.add")
                }
            }
        }
    }

    private func addOther() {
        guard !other.trimmed.isEmpty else { return }
        avoidingText = AvoidListText.adding(other, to: avoidingText)
        other = ""
        fieldFocused = false
    }
}

/// One-tap avoid choice. Selected chips get a checkmark and a filled background, so it's not color alone.
private struct AvoidChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: selected ? "checkmark" : "plus")
                    .font(.subheadline.weight(.bold))
                    .accessibilityHidden(true)
                Text(title).font(.body.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color("AccentFill") : Color(.secondarySystemBackground), in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Color(.separator), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(selected ? "Removes it from your list." : "Adds it to your list.")
        .accessibilityIdentifier("onboarding.chip.\(title)")
    }
}

/// Wraps chips onto new lines as text gets bigger.
private struct OnboardingFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

extension Color {
    /// Muted text that still clears 4.5:1 (system secondary gray is about 3.4:1 on white).
    static let onboardingMuted = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 0.75, alpha: 1) : UIColor(white: 0.35, alpha: 1) })
}

// MARK: - Presenting it

/// Covers the app with the intro on first launch, and again whenever Settings asks for it.
struct OnboardingPresenter: ViewModifier {
    @Binding var avoidingText: String
    var onFinish: () -> Void
    @AppStorage(OnboardingGate.seenDefaultsKey) private var seen = false
    @AppStorage(OnboardingGate.replayDefaultsKey) private var replay = 0
    @State private var isPresented = OnboardingGate.shouldShow(
        seen: UserDefaults.standard.bool(forKey: OnboardingGate.seenDefaultsKey))

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isPresented) {
                OnboardingView(avoidingText: $avoidingText) {
                    seen = true
                    isPresented = false
                    onFinish()
                }
                .sheetTextSize()
            }
            .onChange(of: replay) { isPresented = true }  // Settings > "Show intro again"
    }
}

extension View {
    /// Shows the first-launch intro. `onFinish` runs after Done or Skip (RootView switches to Scan).
    func onboarding(avoidingText: Binding<String>, onFinish: @escaping () -> Void) -> some View {
        modifier(OnboardingPresenter(avoidingText: avoidingText, onFinish: onFinish))
    }
}
