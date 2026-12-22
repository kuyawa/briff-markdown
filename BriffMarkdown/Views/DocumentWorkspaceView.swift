import SwiftUI

struct DocumentWorkspaceView: View {
    @Bindable var model: AppModel
    let palette: AppPalette

    var body: some View {
        HStack(spacing: 0) {
            if model.showsFileSidebar {
                FileSidebarView(model: model, palette: palette)
                    .frame(width: AppLayoutMetrics.sidebarWidth)

                Rectangle()
                    .fill(palette.border)
                    .frame(width: 1)
            }

            VStack(spacing: 0) {
                ZStack {
                    if let document = model.selectedDocument {
                        if document.isLoading {
                            DocumentLoadingPane(document: document, palette: palette)
                        } else if let message = document.loadState.failureMessage {
                            DocumentLoadFailurePane(
                                document: document,
                                message: message,
                                palette: palette
                            ) {
                                model.refreshFolder()
                            }
                        } else {
                            MarkdownPreviewView(
                                document: document,
                                isDark: palette.isDark,
                                fontSize: model.fontSize,
                                scrollRequest: model.scrollRequest,
                                isVisible: model.mode == .preview
                            ) { href in
                                if let current = model.selectedDocument {
                                    model.handleOpenLink(href, from: current)
                                }
                            }
                            .opacity(model.mode == .preview ? 1 : 0)
                            .allowsHitTesting(model.mode == .preview)
                            .accessibilityHidden(model.mode != .preview)

                            if model.mode == .edit {
                                EditorPane(model: model, document: document, palette: palette)
                            }
                        }
                    } else {
                        EmptyFolderPane(model: model, palette: palette)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if model.selectedDocument != nil {
                    DocumentStatusBar(model: model, palette: palette)
                        .frame(height: 30)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.canvas)
    }
}

private struct DocumentStatusBar: View {
    let model: AppModel
    let palette: AppPalette

    var body: some View {
        HStack(spacing: 7) {
            if let document = model.selectedDocument {
                switch document.loadState {
                case .placeholder:
                    Text("Loading preview…")
                        .accessibilityIdentifier("word-count")
                case .failed:
                    Text("Couldn’t load document")
                        .accessibilityIdentifier("word-count")
                case .loaded:
                    Text("\(document.wordCount) words")
                        .accessibilityIdentifier("word-count")

                    statusDot

                    Text(document.wordCount > 0 ? "\(max(1, document.outline.readingMinutes)) min read"
                                                 : "Empty document")

                    statusDot

                    Text(model.mode == .edit ? "Markdown source" : "Preview")
                        .accessibilityIdentifier("active-mode-label")
                }
            }

            Spacer(minLength: 8)

            if model.isSelectedDocumentReady {
                saveIndicator
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(palette.muted)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.chrome)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.border)
                .frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("status-bar")
    }

    private var statusDot: some View {
        Circle()
            .fill(palette.faint.opacity(0.65))
            .frame(width: 2.5, height: 2.5)
    }

    @ViewBuilder
    private var saveIndicator: some View {
        HStack(spacing: 6) {
            switch model.saveState {
            case .idle:
                EmptyView()
            case .saved:
                Circle().fill(palette.success).frame(width: 5, height: 5)
                Text("All changes saved")
                    .accessibilityIdentifier("save-status")
            case .editing:
                Circle().fill(palette.warning).frame(width: 5, height: 5)
                Text("Unsaved changes")
                    .accessibilityIdentifier("save-status")
            case .saving:
                Circle().fill(palette.accent).frame(width: 5, height: 5)
                Text("Saving…")
                    .accessibilityIdentifier("save-status")
            case .failed:
                Circle().fill(palette.danger).frame(width: 5, height: 5)
                Text("Couldn’t save")
                    .foregroundStyle(palette.danger)
                    .accessibilityIdentifier("save-status")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(saveAccessibilityLabel)
    }

    private var saveAccessibilityLabel: String {
        switch model.saveState {
        case .idle: "No save state"
        case .saved: "All changes saved"
        case .editing: "Unsaved changes"
        case .saving: "Saving changes"
        case .failed: "Save failed"
        }
    }
}

private struct DocumentLoadingPane: View {
    let document: MarkdownDocument
    let palette: AppPalette

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.regular)
                .tint(palette.accent)

            Text("Loading “\(document.title)”…")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.text)

            Text("Preparing the preview.")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvas)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Loading preview for \(document.fileName)")
        .accessibilityIdentifier("document-loading")
    }
}

private struct DocumentLoadFailurePane: View {
    let document: MarkdownDocument
    let message: String
    let palette: AppPalette
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 11) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 27, weight: .light))
                .foregroundStyle(palette.warning)

            Text("Couldn’t read “\(document.fileName)”")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.text)

            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            Button("Rescan Folder", action: retry)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.accent)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("document-load-failed")
    }
}

private struct EmptyFolderPane: View {
    let model: AppModel
    let palette: AppPalette

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(palette.card)
                    .frame(width: 76, height: 76)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1)
                    }
                    .shadow(color: palette.shadow, radius: 18, y: 8)

                Image(systemName: "folder")
                    .font(.system(size: 31, weight: .light))
                    .foregroundStyle(palette.muted)

                Circle()
                    .fill(palette.accent)
                    .frame(width: 20, height: 20)
                    .overlay {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .offset(x: 26, y: 25)
            }
            .padding(.bottom, 20)

            Text("No Markdown files here")
                .font(.system(size: 27, weight: .semibold, design: .serif))
                .foregroundStyle(palette.text)
                .padding(.bottom, 8)

            Text("“\(model.folderURL?.lastPathComponent ?? "This folder")” doesn’t contain any top-level .md documents. Add a note or choose another folder.")
                .font(.system(size: 13.5))
                .foregroundStyle(palette.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .frame(maxWidth: 420)
                .padding(.bottom, 22)

            HStack(spacing: 10) {
                Button {
                    model.openFolderPanel()
                } label: {
                    Label("Open Another Folder…", systemImage: "folder")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("empty-folder-open")

                Button {
                    model.refreshFolder()
                } label: {
                    Label("Rescan Folder", systemImage: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(palette.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("empty-folder-rescan")
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("empty-folder-pane")
    }
}
