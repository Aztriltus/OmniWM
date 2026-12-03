// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMIPC

extension WMController {
    func innerGap(for monitor: Monitor) -> CGFloat {
        innerGap(for: monitor, scale: backingScaleFactor(for: monitor))
    }

    func innerGap(for monitor: Monitor, scale: CGFloat) -> CGFloat {
        let key = InnerGapCacheEntry.Key(
            monitor: monitor, scale: scale, revision: settings.layoutConfigurationRevision,
            runtimeGap: workspaceManager.gaps
        )
        if let cachedInnerGap, cachedInnerGap.key == key { return cachedInnerGap.value }
        let rawGap = settings.gaps.settings(for: monitor)?.innerGap == nil
            ? CGFloat(workspaceManager.gaps)
            : settings.gaps.resolved(for: monitor).innerGap
        let value = max(rawGap, borderClearance(scale: scale))
        cachedInnerGap = InnerGapCacheEntry(key: key, value: value)
        return value
    }

    func innerGap(for workspaceId: WorkspaceDescriptor.ID) -> CGFloat {
        guard let monitor = workspaceManager.monitor(for: workspaceId) else {
            return CGFloat(workspaceManager.gaps)
        }
        return innerGap(for: monitor)
    }

    func resolvedDwindleSettings(for monitor: Monitor) -> ResolvedDwindleSettings {
        resolvedDwindleSettings(for: monitor, scale: backingScaleFactor(for: monitor))
    }

    func resolvedDwindleSettings(for monitor: Monitor, scale: CGFloat) -> ResolvedDwindleSettings {
        let resolved = settings.dwindle.resolved(for: monitor)
        return ResolvedDwindleSettings(
            smartSplit: resolved.smartSplit,
            defaultSplitRatio: resolved.defaultSplitRatio,
            splitWidthMultiplier: resolved.splitWidthMultiplier,
            singleWindowFit: resolved.singleWindowFit,
            useGlobalGaps: resolved.useGlobalGaps,
            innerGap: max(resolved.innerGap, borderClearance(scale: scale))
        )
    }

    func layoutFrames(
        for monitor: Monitor,
        scale: CGFloat
    ) -> MonitorLayoutFrames {
        let key = MonitorLayoutCacheEntry.Key(
            monitor: monitor, scale: scale, revision: settings.layoutConfigurationRevision
        )
        if let cachedMonitorLayout, cachedMonitorLayout.key == key { return cachedMonitorLayout.value }
        let value = buildLayoutFrames(for: monitor, scale: scale)
        cachedMonitorLayout = MonitorLayoutCacheEntry(key: key, value: value)
        return value
    }

    private func buildLayoutFrames(for monitor: Monitor, scale: CGFloat) -> MonitorLayoutFrames {
        let reserved = Struts.zero
        let borderReservation = Struts.zero
        let gaps = settings.gaps.resolved(for: monitor)
        let menuBarInset = max(0, monitor.frame.maxY - monitor.visibleFrame.maxY)
        let normalizedTop = normalizedTopStrut(
            top: gaps.outerGapTop,
            menuBarInset: menuBarInset,
            reservedTopInset: 0
        )
        let rawStruts = Struts(
            left: gaps.outerGapLeft,
            right: gaps.outerGapRight,
            top: normalizedTop,
            bottom: gaps.outerGapBottom
        )
        let clearance = borderClearance(scale: scale)
        let effectiveStruts = Struts(
            left: max(rawStruts.left, borderReservation.left + clearance),
            right: max(rawStruts.right, borderReservation.right + clearance),
            top: max(rawStruts.top, borderReservation.top + clearance),
            bottom: max(rawStruts.bottom, borderReservation.bottom + clearance)
        )
        let rawWorkingFrame = computeWorkingArea(parentArea: monitor.visibleFrame, scale: scale, struts: rawStruts)
        let workingFrame = computeWorkingArea(parentArea: monitor.visibleFrame, scale: scale, struts: effectiveStruts)
        let fullscreenLayoutFrame: CGRect
        let borderSafeFillFrame: CGRect
        if gaps.fullscreenUsesOuterGaps {
            fullscreenLayoutFrame = rawWorkingFrame
            borderSafeFillFrame = workingFrame
        } else {
            (fullscreenLayoutFrame, borderSafeFillFrame) = ungappedFullscreenFrames(
                for: monitor, scale: scale, reserved: reserved, borderReservation: borderReservation,
                clearance: clearance
            )
        }
        return MonitorLayoutFrames(
            workingFrame: workingFrame,
            borderSafeFillFrame: borderSafeFillFrame,
            fullscreenLayoutFrame: fullscreenLayoutFrame
        )
    }

    func niriInteractionGeometry(
        for monitor: Monitor
    ) -> NiriInteractionGeometry {
        niriInteractionGeometry(for: monitor, scale: backingScaleFactor(for: monitor))
    }

    func niriInteractionGeometry(
        for monitor: Monitor,
        scale: CGFloat
    ) -> NiriInteractionGeometry {
        let gap = innerGap(for: monitor, scale: scale)
        let frames = layoutFrames(for: monitor, scale: scale)
        return NiriInteractionGeometry(
            workingFrame: niriWorkingFrame(frames.workingFrame, gap: gap),
            innerGap: gap,
            scale: scale
        )
    }

    func insetWorkingFrame(for monitor: Monitor) -> CGRect {
        let scale = backingScaleFactor(for: monitor)
        return layoutFrames(for: monitor, scale: scale).workingFrame
    }

    func computeMonitorWorkingFrame(for monitor: borrowing Monitor) -> CGRect {
        buildLayoutFrames(for: monitor, scale: monitor.backingScale).workingFrame
    }

    func niriWorkingFrame(for monitor: Monitor) -> CGRect {
        let scale = backingScaleFactor(for: monitor)
        let frames = layoutFrames(for: monitor, scale: scale)
        return niriWorkingFrame(frames.workingFrame, gap: innerGap(for: monitor, scale: scale))
    }

    func niriWorkingFrame(_ workingFrame: CGRect, gap: CGFloat) -> CGRect {
        guard settings.niri.edgeGaps else { return workingFrame.insetBy(dx: -gap, dy: -gap) }
        return workingFrame
    }

    func niriFullscreenLayoutFrame(
        _ fullscreenLayoutFrame: CGRect,
        workingFrame: CGRect,
        monitor: Monitor,
        gap: CGFloat
    ) -> CGRect {
        guard settings.gaps.resolvedFullscreenUsesOuterGaps(for: monitor) else { return fullscreenLayoutFrame }
        return niriWorkingFrame(workingFrame, gap: gap).insetBy(dx: gap, dy: gap)
    }

    func fullscreenLayoutFrame(for monitor: Monitor) -> CGRect {
        let scale = backingScaleFactor(for: monitor)
        return layoutFrames(for: monitor, scale: scale).fullscreenLayoutFrame
    }

    func borderSafeFillFrame(for monitor: Monitor) -> CGRect {
        let scale = backingScaleFactor(for: monitor)
        return layoutFrames(for: monitor, scale: scale).borderSafeFillFrame
    }

    func backingScaleFactor(for monitor: Monitor) -> CGFloat {
        layoutRefreshController.backingScale(for: monitor)
    }

    private func borderClearance(scale: CGFloat) -> CGFloat {
        BorderConfig.layoutClearance(
            enabled: settings.borders.enabled,
            width: CGFloat(settings.borders.width),
            scale: scale
        )
    }

    private func ungappedFullscreenFrames(
        for monitor: Monitor,
        scale: CGFloat,
        reserved: Struts,
        borderReservation: Struts,
        clearance: CGFloat
    ) -> (layout: CGRect, borderSafe: CGRect) {
        let layout = computeWorkingArea(
            parentArea: monitor.visibleFrame,
            scale: scale,
            struts: reserved
        )
        let borderSafe = computeWorkingArea(
            parentArea: monitor.visibleFrame,
            scale: scale,
            struts: Struts(
                left: max(reserved.left, borderReservation.left + clearance),
                right: max(reserved.right, borderReservation.right + clearance),
                top: max(reserved.top, borderReservation.top + clearance),
                bottom: max(reserved.bottom, borderReservation.bottom + clearance)
            )
        )
        return (layout, borderSafe)
    }
}

extension Struts {
    var ipcInsets: IPCInsets {
        IPCInsets(top: Double(top), left: Double(left), bottom: Double(bottom), right: Double(right))
    }
}
