// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct StatusMenuControlPreviewView: View {
    let preview: StatusMenuControlPreview
    let animationsEnabled: Bool

    var body: some View {
        if animationsEnabled, isAnimated {
            TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
                StatusMenuControlPreviewCanvas(
                    preview: preview,
                    phase: StatusMenuControlPreviewPhase(
                        timeInterval: context.date.timeIntervalSinceReferenceDate
                    )
                )
            }
        } else {
            StatusMenuControlPreviewCanvas(preview: preview, phase: .staticEnd)
        }
    }

    private var isAnimated: Bool {
        switch preview {
        case .focusMouse,
             .mouseToFocused:
            true
        case .focusedWindow:
            false
        }
    }
}

private struct StatusMenuControlPreviewCanvas: View {
    let preview: StatusMenuControlPreview
    let phase: StatusMenuControlPreviewPhase

    private let accent = Color(nsColor: .controlAccentColor)
    private let label = Color(nsColor: .labelColor)
    private let secondary = Color(nsColor: .secondaryLabelColor)
    private let tertiary = Color(nsColor: .tertiaryLabelColor)
    private let window = Color(nsColor: .windowBackgroundColor)

    private var progress: CGFloat {
        phase.progress
    }

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 72, y: size.height / 72)
            switch preview {
            case .focusedWindow:
                drawFocusedWindow(in: &context)
            case .focusMouse:
                drawFocusMouse(in: &context)
            case .mouseToFocused:
                drawMouseToFocused(in: &context)
            }
        }
    }
}

extension StatusMenuControlPreviewCanvas {
    private func drawFocusedWindow(in context: inout GraphicsContext) {
        let rect = CGRect(x: 8, y: 11, width: 56, height: 47)
        drawWindow(rect, focused: true, in: &context)
        drawContent(in: rect.insetBy(dx: 8, dy: 13), in: &context)
    }

    private func drawFocusMouse(in context: inout GraphicsContext) {
        let left = CGRect(x: 4, y: 14, width: 29, height: 39)
        let right = CGRect(x: 39, y: 14, width: 29, height: 39)
        drawWindow(left, focused: progress < 0.5, in: &context)
        drawWindow(right, focused: progress >= 0.5, in: &context)
        drawCursor(
            at: CGPoint(x: 20 + 33 * progress, y: 34),
            in: &context
        )
    }

    private func drawMouseToFocused(in context: inout GraphicsContext) {
        let left = CGRect(x: 4, y: 14, width: 29, height: 39)
        let right = CGRect(x: 39, y: 14, width: 29, height: 39)
        drawWindow(left, focused: progress < 0.12, in: &context)
        drawWindow(right, focused: progress >= 0.12, in: &context)
        let cursorProgress = min(max((progress - 0.25) / 0.75, 0), 1)
        drawCursor(
            at: CGPoint(x: 20 + 33 * cursorProgress, y: 36),
            in: &context
        )
    }

    private func drawWindow(
        _ rect: CGRect,
        focused: Bool,
        in context: inout GraphicsContext
    ) {
        let path = Path(roundedRect: rect, cornerRadius: 4)
        context.fill(path, with: .color(window.opacity(0.9)))
        context.stroke(
            path,
            with: .color(focused ? accent : tertiary.opacity(0.55)),
            lineWidth: focused ? 2.4 : 1
        )
        var titleBar = Path()
        titleBar.move(to: CGPoint(x: rect.minX, y: rect.minY + 8))
        titleBar.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 8))
        context.stroke(titleBar, with: .color(tertiary.opacity(0.35)), lineWidth: 1)
    }

    private func drawContent(in rect: CGRect, in context: inout GraphicsContext) {
        for index in 0 ..< 3 {
            let line = CGRect(
                x: rect.minX,
                y: rect.minY + CGFloat(index) * 7,
                width: rect.width * (index == 2 ? 0.58 : 1),
                height: 3
            )
            context.fill(
                Path(roundedRect: line, cornerRadius: 1.5),
                with: .color(secondary.opacity(0.3))
            )
        }
    }

    private func drawCursor(at point: CGPoint, in context: inout GraphicsContext) {
        var cursor = Path()
        cursor.move(to: CGPoint(x: point.x - 4, y: point.y - 7))
        cursor.addLine(to: CGPoint(x: point.x + 5, y: point.y + 1))
        cursor.addLine(to: CGPoint(x: point.x, y: point.y + 2))
        cursor.addLine(to: CGPoint(x: point.x + 3, y: point.y + 8))
        cursor.addLine(to: CGPoint(x: point.x, y: point.y + 9))
        cursor.addLine(to: CGPoint(x: point.x - 3, y: point.y + 3))
        cursor.addLine(to: CGPoint(x: point.x - 6, y: point.y + 6))
        cursor.closeSubpath()
        context.fill(cursor, with: .color(label))
        context.stroke(cursor, with: .color(window), lineWidth: 1)
    }
}
