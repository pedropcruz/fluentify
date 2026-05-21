import SwiftUI
import FluentifyCore
import OllamaClient

struct TranslationPanelView: View {
    @Bindable var viewModel: TranslationViewModel
    @State private var showingCopiedToast = false
    @State private var showingShortcutsHelp = false

    // MARK: - Adaptive sizing

    /// Global UI multiplier derived from the current screen's logical width.
    /// Keeps chrome readable on a 4K monitor without forcing a settings panel.
    private var screenScale: CGFloat {
        let width = Double(NSScreen.main?.frame.width ?? 1512)
        return CGFloat(Typography.screenScaleMultiplier(forScreenWidth: width))
    }

    /// Input font size scales with content length (shorter = bigger) and screen.
    private var inputFontSize: CGFloat {
        CGFloat(Typography.contentFontSize(forCharacterCount: viewModel.inputText.count)) * screenScale
    }

    /// Output font size scales independently from input.
    private var outputFontSize: CGFloat {
        CGFloat(Typography.contentFontSize(forCharacterCount: viewModel.outputText.count)) * screenScale
    }

    /// Base size for the caption-tier UI (counter, hint, error). Scales with
    /// screen so it doesn't shrink on 4K.
    private var captionFontSize: CGFloat { 12 * screenScale }
    private var iconFontSize: CGFloat { 13 * screenScale }
    private var columnMinHeight: CGFloat { 220 * screenScale }

    var body: some View {
        VStack(alignment: .leading, spacing: 12 * screenScale) {
            // Hidden shortcut buttons — keep them off-screen but in the responder
            // chain so ⌘C / Esc / ⌘W fire regardless of which subview is focused.
            shortcutButtons

            languageRow

            // Two columns side-by-side
            HStack(alignment: .top, spacing: 12) {
                inputColumn
                outputColumn
            }

            footerRow

            if let message = viewModel.errorMessage {
                errorBanner(message: message)
            }
        }
        .padding(16)
    }

    // MARK: - Language pickers + swap

    private var languageRow: some View {
        HStack(spacing: 12 * screenScale) {
            languagePicker(
                title: "Source",
                selection: sourceBinding,
                alignment: .trailing
            )

            Button(action: { viewModel.swapDirection() }) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: iconFontSize))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isTranslating)
            .help("Swap translation direction")

            languagePicker(
                title: "Target",
                selection: targetBinding,
                alignment: .leading
            )
        }
    }

    private func languagePicker(
        title: String,
        selection: Binding<Language>,
        alignment: HorizontalAlignment
    ) -> some View {
        Picker(title, selection: selection) {
            Text("English").tag(Language.en)
            Text("Portuguese (Portugal)").tag(Language.pt)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .font(.system(size: iconFontSize))
        .disabled(viewModel.isTranslating)
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    }

    private var sourceBinding: Binding<Language> {
        Binding(
            get: { viewModel.detectedSourceLanguage },
            set: { viewModel.selectSourceLanguage($0) }
        )
    }

    private var targetBinding: Binding<Language> {
        Binding(
            get: { viewModel.derivedTargetLanguage },
            set: { viewModel.selectTargetLanguage($0) }
        )
    }

    // MARK: - Footer (counter | live hint | copy)

    private var footerRow: some View {
        HStack(spacing: 12 * screenScale) {
            Text("\(viewModel.inputText.count) / \(OllamaClient.defaultMaxInputCharacters)")
                .font(.system(size: captionFontSize))
                .monospacedDigit()
                .foregroundStyle(counterColor)
                .fontWeight(counterIsAlert ? .semibold : .regular)

            Spacer()

            Text(viewModel.gate.isInColdStart
                 ? "Preparing model… first translation can take 5–15 s"
                 : "Live — translation updates as you type")
                .font(.system(size: captionFontSize))
                .foregroundStyle(.secondary)

            Spacer()

            Button("Copy", action: copyOutputToClipboard)
                .disabled(viewModel.outputText.isEmpty || viewModel.isTranslating)
                .overlay(alignment: .topTrailing) {
                    if showingCopiedToast {
                        Label("Translation copied to clipboard", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.primary, .green)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.secondary.opacity(0.25), lineWidth: 0.5)
                            )
                            .fixedSize(horizontal: true, vertical: true)
                            .offset(y: -34)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .offset(y: 6)))
                    }
                }
                .animation(.easeInOut(duration: 0.18), value: showingCopiedToast)

            Button {
                showingShortcutsHelp.toggle()
            } label: {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: iconFontSize))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Keyboard shortcuts")
            .popover(isPresented: $showingShortcutsHelp, arrowEdge: .bottom) {
                shortcutsHelpPopover
            }
        }
    }

    // MARK: - Shortcuts help popover

    private var shortcutsHelpPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keyboard shortcuts")
                .font(.headline)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                shortcutRow(keys: "⌘C", description: "Copy translation")
                shortcutRow(keys: "Esc", description: "Cancel and close panel")
                shortcutRow(keys: "⌘W", description: "Cancel and close panel")
                shortcutRow(keys: "⌘Q", description: "Quit Fluentify")
            }
        }
        .padding(14)
        .frame(width: 260)
    }

    private func shortcutRow(keys: String, description: String) -> some View {
        HStack(spacing: 12) {
            Text(keys)
                .font(.system(.callout, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                .frame(minWidth: 44, alignment: .center)
            Text(description)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: - Keyboard shortcuts (T12)

    /// Hidden buttons that exist only to register keyboard shortcuts in SwiftUI's
    /// responder chain. ⌘C copies the last translation, Esc and ⌘W dismiss the
    /// panel (cancelling any in-flight request and wiping state).
    private var shortcutButtons: some View {
        ZStack {
            Button("Copy", action: copyOutputToClipboard)
                .keyboardShortcut("c", modifiers: .command)
                .disabled(viewModel.outputText.isEmpty)
            Button("Dismiss", action: dismissPanel)
                .keyboardShortcut(.escape, modifiers: [])
            Button("Close", action: dismissPanel)
                .keyboardShortcut("w", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func copyOutputToClipboard() {
        guard !viewModel.outputText.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(viewModel.outputText, forType: .string)
        showCopiedToast()
    }

    private func dismissPanel() {
        viewModel.dismiss()
        NSApp.keyWindow?.performClose(nil)
    }

    // MARK: - Error banner

    private func errorBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - Input side

    private var inputColumn: some View {
        TextEditor(text: $viewModel.inputText)
            .font(.system(size: inputFontSize))
            .frame(maxWidth: .infinity, minHeight: columnMinHeight)
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
            )
            .disabled(viewModel.gate.isInColdStart)
            .opacity(viewModel.gate.isInColdStart ? 0.5 : 1.0)
    }

    /// Counter colour state. Four bands by used fraction:
    /// - empty: dim grey (no commitment yet)
    /// - 1–80 %: primary (you've typed something, plenty of room)
    /// - 80–100 %: orange (approaching the cap)
    /// - >100 %: red (over — pre-flight will block the request)
    private var counterColor: Color {
        let used = viewModel.inputText.count
        let cap = OllamaClient.defaultMaxInputCharacters
        if used == 0 { return .secondary }
        if used > cap { return .red }
        if Double(used) / Double(cap) >= 0.8 { return .orange }
        return .primary
    }

    private var counterIsAlert: Bool {
        let used = viewModel.inputText.count
        let cap = OllamaClient.defaultMaxInputCharacters
        return used > cap || (Double(used) / Double(cap) >= 0.8)
    }

    // MARK: - Output side

    private var outputColumn: some View {
        ZStack {
            ScrollView {
                Text(viewModel.outputText.isEmpty ? "—" : viewModel.outputText)
                    .font(.system(size: outputFontSize))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(8)
                    .foregroundStyle(viewModel.outputText.isEmpty ? .secondary : .primary)
            }
            if viewModel.gate.isInColdStart {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Preparing model…")
                        .font(.system(size: captionFontSize))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, minHeight: columnMinHeight)
        .background(Color(nsColor: .textBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
        )
    }

    private func showCopiedToast() {
        showingCopiedToast = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            showingCopiedToast = false
        }
    }
}
