// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct SkyLightSurfaceFunctions {
    typealias NewWindowFunc = @convention(c) (
        Int32,
        Int32,
        Float,
        Float,
        CFTypeRef,
        UnsafeMutablePointer<UInt32>
    ) -> CGError
    typealias ReleaseWindowFunc = @convention(c) (Int32, UInt32) -> CGError
    typealias SetWindowResolutionFunc = @convention(c) (Int32, UInt32, Float) -> CGError
    typealias SetWindowOpacityFunc = @convention(c) (Int32, UInt32, Int32) -> CGError
    typealias SetWindowPropertyFunc = @convention(c) (Int32, UInt32, CFString, CFTypeRef) -> CGError
    typealias CopyWindowPropertyFunc = @convention(c) (
        Int32,
        UInt32,
        CFString,
        UnsafeMutablePointer<CFTypeRef?>
    ) -> CGError
    typealias NewRegionWithRectFunc = @convention(c) (UnsafePointer<CGRect>, UnsafeMutablePointer<CFTypeRef?>)
        -> CGError
    typealias TransactionSetWindowLevelFunc = @convention(c) (CFTypeRef, UInt32, Int32) -> Void
    typealias CaptureWindowListFunc = @convention(c) (
        Int32, UnsafeMutablePointer<UInt32>, UInt32, UInt32
    ) -> Unmanaged<CFArray>?

    let newWindow: NewWindowFunc
    let releaseWindow: ReleaseWindowFunc
    let setWindowResolution: SetWindowResolutionFunc
    let setWindowOpacity: SetWindowOpacityFunc
    let setWindowProperty: SetWindowPropertyFunc?
    let copyWindowProperty: CopyWindowPropertyFunc?
    let newRegionWithRect: NewRegionWithRectFunc
    let transactionSetWindowLevel: TransactionSetWindowLevelFunc
    let captureWindowList: CaptureWindowListFunc?

    init(resolver: inout SkyLightSymbolResolver) {
        newWindow = resolver.resolve("SLSNewWindow", as: NewWindowFunc.self)
        releaseWindow = resolver.resolve("SLSReleaseWindow", as: ReleaseWindowFunc.self)
        setWindowResolution = resolver.resolve("SLSSetWindowResolution", as: SetWindowResolutionFunc.self)
        setWindowOpacity = resolver.resolve("SLSSetWindowOpacity", as: SetWindowOpacityFunc.self)
        setWindowProperty = resolver.resolveOptional("SLSSetWindowProperty", as: SetWindowPropertyFunc.self)
        copyWindowProperty = resolver.resolveOptional("SLSCopyWindowProperty", as: CopyWindowPropertyFunc.self)
        newRegionWithRect = resolver.resolve("CGSNewRegionWithRect", as: NewRegionWithRectFunc.self)
        transactionSetWindowLevel = resolver.resolve(
            "SLSTransactionSetWindowLevel",
            as: TransactionSetWindowLevelFunc.self
        )
        captureWindowList = resolver.resolveOptional("SLSHWCaptureWindowList", as: CaptureWindowListFunc.self)
    }
}
