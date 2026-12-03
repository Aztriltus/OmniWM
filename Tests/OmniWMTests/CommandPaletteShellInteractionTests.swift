// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import OmniWMShellCore
import XCTest

@MainActor
final class CommandPaletteShellInteractionTests: XCTestCase {

    private func drawn(_ shell: CommandPaletteShellPresenter, until condition: @escaping () -> Bool) async {
        if condition() { return }
        let tree = expectation(description: "The shell draws the requested interaction state")
        let previous = shell.onTree
        defer { shell.onTree = previous }
        shell.onTree = {
            previous?()
            guard condition() else { return }
            shell.onTree = previous
            tree.fulfill()
        }
        await fulfillment(of: [tree], timeout: failureBound)
    }

    private func readOnlyInput(_ shell: CommandPaletteShellPresenter) -> ShellTextInput? {
        shell.surface.textInputs.values.first {
            $0.editor != nil && shell.surface.layout.core.contains($0.handle)
                && !shell.surface.layout.core.content(of: $0.handle).inputEditable
        }
    }

    private func drawsText(_ shell: CommandPaletteShellPresenter, _ text: String) -> Bool {
        !shell.surface.layout.core.elements(matching: {
            $0.text != 0 && shell.surface.text?.string($0.text) == text
        }).isEmpty
    }

    private func point(_ shell: CommandPaletteShellPresenter, id: String) throws -> CGPoint {
        let row = try XCTUnwrap(shell.surface.layout.handle(forKey: id))
        let frame = CGRect(shell.surface.layout.core.absoluteFrame(of: row))
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func fullyVisible(_ shell: CommandPaletteShellPresenter, id: String) -> Bool {
        guard let row = shell.surface.layout.handle(forKey: id),
              let list = shell.surface.layout.handle(forKey: CommandPaletteShellPresenter.resultsKey)
        else { return false }
        let frame = shell.surface.layout.core.absoluteFrame(of: row)
        let viewport = shell.surface.layout.core.absoluteFrame(of: list)
        return frame.y >= viewport.y && frame.y + frame.height <= viewport.y + viewport.height
    }
}
