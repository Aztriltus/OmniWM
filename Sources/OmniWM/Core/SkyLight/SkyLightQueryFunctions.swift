// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct SkyLightQueryFunctions {
    typealias WindowQueryWindowsFunc = @convention(c) (Int32, CFArray, UInt) -> Unmanaged<CFTypeRef>?
    typealias WindowQueryResultCopyWindowsFunc = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
    typealias WindowIteratorGetCountFunc = @convention(c) (CFTypeRef) -> Int32
    typealias WindowIteratorAdvanceFunc = @convention(c) (CFTypeRef) -> Bool
    typealias WindowIteratorGetBoundsFunc = @convention(c) (CFTypeRef) -> CGRect
    typealias WindowIteratorGetWindowIDFunc = @convention(c) (CFTypeRef) -> UInt32
    typealias WindowIteratorGetPIDFunc = @convention(c) (CFTypeRef) -> Int32
    typealias WindowIteratorGetLevelFunc = @convention(c) (CFTypeRef) -> Int32
    typealias WindowIteratorGetTagsFunc = @convention(c) (CFTypeRef) -> UInt64
    typealias WindowIteratorGetAttributesFunc = @convention(c) (CFTypeRef) -> UInt32
    typealias WindowIteratorGetParentIDFunc = @convention(c) (CFTypeRef) -> UInt32

    let windowQueryWindows: WindowQueryWindowsFunc
    let windowQueryResultCopyWindows: WindowQueryResultCopyWindowsFunc
    let windowIteratorGetCount: WindowIteratorGetCountFunc
    let windowIteratorAdvance: WindowIteratorAdvanceFunc
    let windowIteratorGetBounds: WindowIteratorGetBoundsFunc
    let windowIteratorGetWindowID: WindowIteratorGetWindowIDFunc
    let windowIteratorGetPID: WindowIteratorGetPIDFunc
    let windowIteratorGetLevel: WindowIteratorGetLevelFunc
    let windowIteratorGetTags: WindowIteratorGetTagsFunc
    let windowIteratorGetAttributes: WindowIteratorGetAttributesFunc
    let windowIteratorGetParentID: WindowIteratorGetParentIDFunc

    init(resolver: inout SkyLightSymbolResolver) {
        windowQueryWindows = resolver.resolve("SLSWindowQueryWindows", as: WindowQueryWindowsFunc.self)
        windowQueryResultCopyWindows = resolver.resolve(
            "SLSWindowQueryResultCopyWindows",
            as: WindowQueryResultCopyWindowsFunc.self
        )
        windowIteratorGetCount = resolver.resolve("SLSWindowIteratorGetCount", as: WindowIteratorGetCountFunc.self)
        windowIteratorAdvance = resolver.resolve("SLSWindowIteratorAdvance", as: WindowIteratorAdvanceFunc.self)
        windowIteratorGetBounds = resolver.resolve("SLSWindowIteratorGetBounds", as: WindowIteratorGetBoundsFunc.self)
        windowIteratorGetWindowID = resolver.resolve(
            "SLSWindowIteratorGetWindowID",
            as: WindowIteratorGetWindowIDFunc.self
        )
        windowIteratorGetPID = resolver.resolve("SLSWindowIteratorGetPID", as: WindowIteratorGetPIDFunc.self)
        windowIteratorGetLevel = resolver.resolve("SLSWindowIteratorGetLevel", as: WindowIteratorGetLevelFunc.self)
        windowIteratorGetTags = resolver.resolve("SLSWindowIteratorGetTags", as: WindowIteratorGetTagsFunc.self)
        windowIteratorGetAttributes = resolver.resolve(
            "SLSWindowIteratorGetAttributes",
            as: WindowIteratorGetAttributesFunc.self
        )
        windowIteratorGetParentID = resolver.resolve(
            "SLSWindowIteratorGetParentID",
            as: WindowIteratorGetParentIDFunc.self
        )
    }
}
