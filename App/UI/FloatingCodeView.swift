import AppKit
import SwiftUI

enum PopoverArrowEdge: Sendable {
    case none
    case top
    case bottom
}

private struct PopoverBubbleShape: Shape {
    let arrowEdge: PopoverArrowEdge
    var arrowOffsetFromLeading: CGFloat = 28
    let cornerRadius: CGFloat = 11
    let arrowWidth: CGFloat = 14
    let arrowHeight: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        let topInset: CGFloat = arrowEdge == .top ? arrowHeight : 0
        let bottomInset: CGFloat = arrowEdge == .bottom ? arrowHeight : 0
        let bodyRect = CGRect(
            x: rect.minX,
            y: rect.minY + topInset,
            width: rect.width,
            height: max(0, rect.height - topInset - bottomInset)
        )

        let r = min(cornerRadius, bodyRect.width / 2, bodyRect.height / 2)
        let arrowCenterX = min(
            max(bodyRect.minX + arrowOffsetFromLeading, bodyRect.minX + r + arrowWidth / 2),
            bodyRect.maxX - r - arrowWidth / 2
        )
        let halfArrow = arrowWidth / 2

        var path = Path()
        // Top-left corner start
        path.move(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY))

        if arrowEdge == .top {
            path.addLine(to: CGPoint(x: arrowCenterX - halfArrow, y: bodyRect.minY))
            path.addLine(to: CGPoint(x: arrowCenterX, y: rect.minY))
            path.addLine(to: CGPoint(x: arrowCenterX + halfArrow, y: bodyRect.minY))
        }

        // Top-right corner
        path.addLine(to: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY))
        path.addArc(
            center: CGPoint(x: bodyRect.maxX - r, y: bodyRect.minY + r),
            radius: r,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )

        // Bottom-right corner
        path.addLine(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - r))
        path.addArc(
            center: CGPoint(x: bodyRect.maxX - r, y: bodyRect.maxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )

        if arrowEdge == .bottom {
            path.addLine(to: CGPoint(x: arrowCenterX + halfArrow, y: bodyRect.maxY))
            path.addLine(to: CGPoint(x: arrowCenterX, y: rect.maxY))
            path.addLine(to: CGPoint(x: arrowCenterX - halfArrow, y: bodyRect.maxY))
        }

        // Bottom-left corner
        path.addLine(to: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY))
        path.addArc(
            center: CGPoint(x: bodyRect.minX + r, y: bodyRect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )

        // Left edge back to top-left corner
        path.addLine(to: CGPoint(x: bodyRect.minX, y: bodyRect.minY + r))
        path.addArc(
            center: CGPoint(x: bodyRect.minX + r, y: bodyRect.minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )

        path.closeSubpath()
        return path
    }
}

private struct PopoverMaterialBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .popover
        nsView.blendingMode = .behindWindow
        nsView.state = .active
    }
}

struct FloatingCodeView: View {
    let event: VerificationCodeEvent
    let arrowEdge: PopoverArrowEdge
    var arrowOffsetFromLeading: CGFloat = 28
    let onCopy: () -> Void
    let onFill: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false
    @State private var copiedFeedback = false

    private let arrowHeight: CGFloat = 7

    private var sourceSubtitle: String {
        let base: String
        switch event.source {
        case .messages:
            base = String(localized: "floating.from_messages")
        case .mail:
            base = String(localized: "floating.from_mail")
        case .test:
            base = "Sesame"
        }

        let trimmedSender = event.sender.trimmingCharacters(in: .whitespacesAndNewlines)
        let ignoredDefaults = ["Messages", "Mail", "Sesame"]
        if !trimmedSender.isEmpty && !ignoredDefaults.contains(trimmedSender) {
            return "\(base) · \(trimmedSender)"
        }
        return base
    }

    private var sourceIconName: String {
        switch event.source {
        case .messages: return "message.fill"
        case .mail: return "envelope.fill"
        case .test: return "checkmark.message.fill"
        }
    }

    private var sourceIconColor: Color {
        switch event.source {
        case .messages: return .green
        case .mail: return .blue
        case .test: return .accentColor
        }
    }

    var body: some View {
        let bubble = PopoverBubbleShape(
            arrowEdge: arrowEdge,
            arrowOffsetFromLeading: arrowOffsetFromLeading
        )

        ZStack(alignment: .trailing) {
            Button(action: onFill) {
                HStack(spacing: 10) {
                    Image(systemName: sourceIconName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(sourceIconColor)
                        .frame(width: 22, height: 22)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(sourceSubtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Text(event.code)
                            .font(.system(size: 16, weight: .semibold).monospacedDigit())
                            .tracking(0.8)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHovering ? Color.primary.opacity(0.08) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 2) {
                Button {
                    onCopy()
                    copiedFeedback = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        copiedFeedback = false
                    }
                } label: {
                    Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(copiedFeedback ? Color.green : Color.secondary)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("floating.copy"))

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("floating.close"))
            }
            .padding(.trailing, 8)
            .opacity(isHovering ? 1 : 0)
            .allowsHitTesting(isHovering)
            .animation(.easeOut(duration: 0.14), value: isHovering)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .padding(.top, arrowEdge == .top ? arrowHeight : 0)
        .padding(.bottom, arrowEdge == .bottom ? arrowHeight : 0)
        .frame(width: 216)
        .background(PopoverMaterialBackground().clipShape(bubble))
        .overlay(bubble.stroke(Color.primary.opacity(0.14), lineWidth: 0.75))
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
