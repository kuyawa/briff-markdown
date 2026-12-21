import SwiftUI

struct WelcomeView: View {
    let model: AppModel
    let palette: AppPalette

    var body: some View {
        GeometryReader { proxy in
            let showsArtwork = proxy.size.width >= 1120

            ZStack {
                WelcomeBackdrop(palette: palette)

                HStack(spacing: 0) {
                    Spacer(minLength: showsArtwork ? 42 : 24)

                    copyBlock(showsArtwork: showsArtwork)
                        .frame(maxWidth: showsArtwork ? 520 : 570, alignment: .leading)

                    if showsArtwork {
                        Spacer(minLength: 26)
                        WelcomeArtwork(palette: palette)
                            .frame(width: 430, height: 530)
                    }

                    Spacer(minLength: showsArtwork ? 42 : 24)
                }
                .frame(maxWidth: 1280)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome-view")
    }

    private func copyBlock(showsArtwork: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 5, height: 5)
                Text("BRIFF MARKDOWN FOR MAC")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.45)
                    .foregroundStyle(palette.muted)
            }
            .padding(.bottom, 17)

            (
                Text("Read clearly.\n")
                    .foregroundStyle(palette.text)
                + Text("Shape it freely.")
                    .foregroundStyle(palette.accent)
            )
            .font(.system(size: showsArtwork ? 48 : 46, weight: .bold, design: .serif))
            .tracking(-1.2)
            .lineSpacing(-2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 18)

            Text("Open a Markdown file for a focused read — or open a folder and turn it into a shelf of live previews. Edit in place, switch back, and watch tables, formulas, diagrams and footnotes settle into place.")
                .font(.system(size: 14.8, weight: .regular))
                .foregroundStyle(palette.textSecondary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 486, alignment: .leading)
                .padding(.bottom, 26)

            HStack(spacing: 10) {
                WelcomeActionButton(
                    isPrimary: true,
                    title: "Open File…",
                    systemImage: "doc",
                    shortcut: "⌘O",
                    palette: palette,
                    identifier: "welcome-open-file"
                ) {
                    model.openFilePanel()
                }

                WelcomeActionButton(
                    isPrimary: false,
                    title: "Open Folder…",
                    systemImage: "folder",
                    shortcut: "⇧⌘O",
                    palette: palette,
                    identifier: "welcome-open-folder"
                ) {
                    model.openFolderPanel()
                }
            }
            .padding(.bottom, 14)

            Button {
                model.openSampleVault()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Explore the Sample Vault")
                        .font(.system(size: 12.5, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .offset(x: 1)
                }
                .foregroundStyle(palette.link)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open a ready-made folder of notes that showcases the preview")
            .accessibilityIdentifier("welcome-samples")
            .padding(.bottom, 22)

            Text("Tables  ·  Math  ·  Mermaid  ·  Syntax colour  ·  Footnotes")
                .font(.system(size: 10.3, weight: .semibold))
                .tracking(0.15)
                .foregroundStyle(palette.faint)
                .lineLimit(1)
                .minimumScaleFactor(0.86)
                .padding(.bottom, 26)

            HStack(spacing: 8) {
                Image(systemName: "arrow.down.doc")
                    .font(.system(size: 11.5, weight: .medium))
                Text("Or drop a Markdown file or folder anywhere")
                    .font(.system(size: 11.5, weight: .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(palette.muted)
            .padding(.horizontal, 13)
            .frame(height: 35)
            .frame(maxWidth: 365)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.field.opacity(0.55))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        palette.borderStrong,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                    )
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Or drop a Markdown file or folder anywhere in the window")
        }
        .padding(.vertical, 24)
    }
}

private struct WelcomeBackdrop: View {
    let palette: AppPalette

    var body: some View {
        ZStack {
            palette.canvas

            LinearGradient(
                colors: [
                    palette.canvas,
                    palette.sidebar.opacity(palette.isDark ? 0.55 : 0.38),
                    palette.canvas,
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            GeometryReader { proxy in
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.accent.opacity(palette.isDark ? 0.16 : 0.075), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 380
                        )
                    )
                    .frame(width: 760, height: 760)
                    .position(x: proxy.size.width * 0.86, y: proxy.size.height * 0.04)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.link.opacity(palette.isDark ? 0.075 : 0.055), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 330
                        )
                    )
                    .frame(width: 660, height: 660)
                    .position(x: proxy.size.width * 0.05, y: proxy.size.height * 0.96)

                // A whisper of drafting-paper dots, fading toward the edges.
                Canvas { context, size in
                    let spacing: CGFloat = 27
                    var dots = Path()
                    var y: CGFloat = 20
                    while y < size.height {
                        var x: CGFloat = 20
                        while x < size.width {
                            dots.addEllipse(in: CGRect(x: x, y: y, width: 1.2, height: 1.2))
                            x += spacing
                        }
                        y += spacing
                    }
                    context.fill(dots, with: .color(palette.text.opacity(palette.isDark ? 0.07 : 0.055)))
                }
                .mask {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.9), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct WelcomeActionButton: View {
    let isPrimary: Bool
    let title: String
    let systemImage: String
    let shortcut: String
    let palette: AppPalette
    let identifier: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))

                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: 5)

                Text(shortcut)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(isPrimary ? Color.white.opacity(0.82) : palette.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isPrimary ? Color.white.opacity(0.15) : palette.field)
                    )
            }
            .foregroundStyle(isPrimary ? palette.onAccent : palette.text)
            .padding(.horizontal, 15)
            .frame(height: 46)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(background)
            }
            .overlay {
                if !isPrimary {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isHovering ? palette.borderStrong : palette.border, lineWidth: 1)
                }
            }
            .shadow(color: isPrimary ? palette.accent.opacity(palette.isDark ? 0.25 : 0.20) : .clear,
                    radius: 14, x: 0, y: 7)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.13), value: isHovering)
        .help("\(title.replacingOccurrences(of: "…", with: "")) (\(shortcut))")
        .accessibilityIdentifier(identifier)
    }

    private var background: Color {
        if isPrimary {
            return isHovering ? palette.accentHover : palette.accent
        }
        return isHovering ? palette.cardSelected : palette.card
    }
}

private struct WelcomeArtwork: View {
    let palette: AppPalette

    var body: some View {
        ZStack {
            Circle()
                .fill(palette.accent.opacity(palette.isDark ? 0.14 : 0.07))
                .frame(width: 330, height: 330)
                .blur(radius: 58)
                .offset(x: 18, y: -120)

            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(palette.card.opacity(0.56))
                .frame(width: 318, height: 414)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 1)
                }
                .rotationEffect(.degrees(5.2))
                .offset(x: 26, y: 20)

            page
                .rotationEffect(.degrees(-3.2))

            floatingChip(systemImage: "eye", text: "Preview", tint: palette.text)
                .offset(x: -151, y: -224)

            floatingChip(systemImage: nil, text: "Aa  16", tint: palette.textSecondary)
                .offset(x: 143, y: -223)

            HStack(spacing: 6) {
                Circle()
                    .fill(palette.success)
                    .frame(width: 6, height: 6)
                Text("Saved")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.chrome)
            )
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1)
            }
            .shadow(color: palette.shadow, radius: 12, x: 0, y: 5)
            .offset(x: 140, y: 202)
        }
        .frame(width: 430, height: 530)
        .accessibilityHidden(true)
    }

    private func floatingChip(systemImage: String?, text: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
            } else {
                Image(systemName: "textformat.size")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(
            Capsule(style: .continuous)
                .fill(palette.chrome)
        )
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        }
        .shadow(color: palette.shadow, radius: 12, x: 0, y: 5)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 4, height: 4)
                Text("FIELD NOTES   /   06")
                    .font(.system(size: 7.8, weight: .bold))
                    .tracking(1.15)
                    .foregroundStyle(palette.muted)
                Spacer()
                Image(systemName: "bookmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.faint)
            }
            .padding(.bottom, 16)

            Text("A quieter way to\nthink in Markdown.")
                .font(.system(size: 27.5, weight: .bold, design: .serif))
                .tracking(-0.65)
                .lineSpacing(-2)
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)

            Text("Read the page, not the markup. Every table, formula and diagram has room to breathe.")
                .font(.system(size: 10.6))
                .lineSpacing(2.8)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 13)

            artworkAlert
                .padding(.bottom, 11)

            artworkCode
                .padding(.bottom, 12)

            Spacer(minLength: 0)

            HStack(spacing: 5) {
                Rectangle()
                    .fill(palette.border)
                    .frame(width: 22, height: 1)
                Text("03 — October")
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(palette.faint)
                Spacer()
                Text("2 min read")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(palette.faint)
            }
        }
        .padding(23)
        .frame(width: 326, height: 452, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(palette.card)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        }
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: 2)
                .fill(palette.accent)
                .frame(width: 64, height: 4)
                .offset(y: 12)
        }
        .shadow(color: palette.shadow, radius: 26, x: 0, y: 16)
    }

    private var artworkAlert: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.link)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("NOTE")
                    .font(.system(size: 7.2, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(palette.link)
                Text("The quietest tool is the one that lets the words come first.")
                    .font(.system(size: 9.5))
                    .lineSpacing(2)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.link.opacity(palette.isDark ? 0.10 : 0.07))
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(palette.link.opacity(0.85))
                .frame(width: 2.5)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(palette.link.opacity(0.20), lineWidth: 1)
        }
    }

    private var artworkCode: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Circle().fill(palette.accent.opacity(0.8)).frame(width: 3.5, height: 3.5)
                Circle().fill(palette.warning.opacity(0.8)).frame(width: 3.5, height: 3.5)
                Circle().fill(palette.success.opacity(0.8)).frame(width: 3.5, height: 3.5)
                Text("swift")
                    .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.faint)
                    .padding(.leading, 3)
                Spacer()
            }
            .padding(.bottom, 2)

            codeLine([
                ("struct", palette.accent),
                (" Note", palette.text),
                (" {", palette.muted),
            ])
            codeLine([
                ("  let", palette.accent),
                (" title", palette.text),
                (": ", palette.muted),
                ("String", palette.warning),
            ])
            codeLine([
                ("}", palette.muted),
            ])
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.field)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        }
    }

    private func codeLine(_ fragments: [(String, Color)]) -> some View {
        var text: Text {
            fragments.dropFirst().reduce(Text(fragments.first?.0 ?? "").foregroundStyle(fragments.first?.1 ?? palette.text)) { partial, fragment in
                partial + Text(fragment.0).foregroundStyle(fragment.1)
            }
        }
        return text
            .font(.system(size: 9.2, weight: .medium, design: .monospaced))
            .lineLimit(1)
    }
}
