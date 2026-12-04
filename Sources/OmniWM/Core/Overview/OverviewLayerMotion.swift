// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import QuartzCore

enum OverviewLayoutUpdate {
    case preserve
    case immediate
    case structural
    case viewport
}

@MainActor
struct OverviewLayerMotion {
    private let layer: CALayer
    private let position: CGPoint
    private let bounds: CGRect
    private let opacity: Float
    private let transform: CATransform3D
    private let modelPosition: CGPoint
    private let modelBounds: CGRect
    private let modelOpacity: Float
    private let modelTransform: CATransform3D
    private let response: Double?

    init(_ layer: CALayer, response: Double? = nil) {
        self.layer = layer
        self.response = response
        position = Self.displayedPosition(of: layer)
        bounds = Self.displayedBounds(of: layer)
        opacity = Self.displayedOpacity(of: layer)
        transform = Self.displayedTransform(of: layer)
        modelPosition = layer.position
        modelBounds = layer.bounds
        modelOpacity = layer.opacity
        modelTransform = layer.transform
    }

    func apply(_ transition: OverviewNativeTransition, at time: CFTimeInterval, replacing: Bool) {
        guard time < transition.startTime + transition.duration else {
            Self.remove(from: layer)
            return
        }
        let transformChanged = !CATransform3DEqualToTransform(modelTransform, layer.transform)
        guard replacing || modelPosition != layer.position || modelBounds != layer.bounds || modelOpacity != layer
            .opacity || transformChanged else { return }
        let animation = transition.makeAnimation(keyPath: "", response: response)
        if replacing {
            animation.beginTime = layer.convertTime(transition.startTime, from: nil)
        } else {
            let remaining = transition.startTime + transition.duration - time
            let rate = transition.duration / remaining
            animation.stiffness *= rate * rate
            animation.damping *= rate
            animation.initialVelocity = 0
            animation.duration = remaining
            animation.beginTime = layer.convertTime(time, from: nil)
        }
        if replacing || modelPosition != layer.position {
            add(
                animation,
                keyPath: "position",
                from: NSValue(point: position),
                to: NSValue(point: layer.position),
                changed: position != layer.position
            )
        }
        if replacing || modelBounds != layer.bounds {
            add(
                animation,
                keyPath: "bounds",
                from: NSValue(rect: bounds),
                to: NSValue(rect: layer.bounds),
                changed: bounds != layer.bounds
            )
        }
        if replacing || modelOpacity != layer.opacity {
            add(
                animation,
                keyPath: "opacity",
                from: opacity,
                to: layer.opacity,
                changed: opacity != layer.opacity
            )
        }
        // A card in the zoom moves by its transform alone (`OverviewCardTransform`); the spring starts from the
        // transform on screen, so a release hands over from the fingers without a jump.
        if replacing || transformChanged {
            add(
                animation,
                keyPath: "transform",
                from: NSValue(caTransform3D: transform),
                to: NSValue(caTransform3D: layer.transform),
                changed: !CATransform3DEqualToTransform(transform, layer.transform)
            )
        }
    }

    static func remove(from layer: CALayer) {
        for key in ["position", "bounds", "opacity", "transform"] { layer.removeAnimation(forKey: "overview.\(key)") }
    }

    static func displayedFrame(of layer: CALayer) -> CGRect {
        let position = displayedPosition(of: layer)
        let bounds = displayedBounds(of: layer)
        let transform = displayedTransform(of: layer)
        guard CATransform3DIsIdentity(transform) else {
            return OverviewCardTransform.frame(
                bounds: bounds.size,
                position: position,
                transform: transform,
                anchorPoint: layer.anchorPoint
            )
        }
        return CGRect(
            x: position.x - bounds.width * layer.anchorPoint.x,
            y: position.y - bounds.height * layer.anchorPoint.y,
            width: bounds.width,
            height: bounds.height
        )
    }

    static func displayedTransform(of layer: CALayer) -> CATransform3D {
        guard let animation = layer.animation(forKey: "overview.transform") as? CABasicAnimation else {
            return layer.transform
        }
        return layer.presentation()?.transform
            ?? (animation.fromValue as? NSValue)?.caTransform3DValue
            ?? layer.transform
    }

    static func displayedBounds(of layer: CALayer) -> CGRect {
        guard let animation = layer.animation(forKey: "overview.bounds") as? CABasicAnimation else {
            return layer.bounds
        }
        return layer.presentation()?.bounds ?? (animation.fromValue as? NSValue)?.rectValue ?? layer.bounds
    }

    static func displayedOpacity(of layer: CALayer, animationKey: String = "overview.opacity") -> Float {
        guard let animation = layer.animation(forKey: animationKey) else {
            return layer.opacity
        }
        return layer.presentation()?.opacity
            ?? ((animation as? CABasicAnimation)?.fromValue as? NSNumber)?.floatValue
            ?? layer.opacity
    }

    private static func displayedPosition(of layer: CALayer) -> CGPoint {
        guard let animation = layer.animation(forKey: "overview.position") as? CABasicAnimation else {
            return layer.position
        }
        return layer.presentation()?.position ?? (animation.fromValue as? NSValue)?.pointValue ?? layer.position
    }

    private func add(
        _ animation: CASpringAnimation,
        keyPath: String,
        from: Any,
        to: Any,
        changed: Bool
    ) {
        let key = "overview.\(keyPath)"
        guard changed else {
            layer.removeAnimation(forKey: key)
            return
        }
        animation.keyPath = keyPath
        animation.fromValue = from
        animation.toValue = to
        layer.add(animation, forKey: key)
    }
}
