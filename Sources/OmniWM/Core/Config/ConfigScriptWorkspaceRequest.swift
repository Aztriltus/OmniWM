// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMScriptHost

struct ConfigScriptWorkspaceRequest: Equatable, Sendable {
    enum Name: String, Sendable {
        case scroll
    }

    let name: Name
    let offset: CGFloat
    let animate: Bool
}

extension ConfigScriptWorkspaceRequest {
    init(_ request: borrowing omni_config_workspace_request) throws(ConfigScriptError) {
        guard let name = try Name(rawValue: Self.string(request.action)) else {
            throw Self.failure("unknown workspace action; the only one left is scroll")
        }
        let options = UnsafeBufferPointer(start: request.options, count: request.option_count)
        let argument: omni_config_field? = request.has_argument ? request.argument : nil
        self.name = name
        guard let argument, argument.kind == OMNI_CONFIG_NUMBER, argument.number_value.isFinite else {
            throw Self.failure("the scroll action needs a finite number of points")
        }
        offset = CGFloat(argument.number_value)
        animate = try Self.booleanOption(
            "animate", in: options, default: true, error: "the scroll options take only animate = true or false"
        )
    }

    private static func booleanOption(
        _ key: String, in options: UnsafeBufferPointer<omni_config_field>,
        default defaultValue: Bool, error: String
    ) throws(ConfigScriptError) -> Bool {
        var value = defaultValue
        for option in options {
            guard try string(option.name) == key, option.kind == OMNI_CONFIG_BOOLEAN else {
                throw failure(error)
            }
            value = option.bool_value
        }
        return value
    }

    private static func string(_ span: omni_config_span) throws(ConfigScriptError) -> String {
        guard let string = String(bytes: UnsafeRawBufferPointer(start: span.data, count: span.length), encoding: .utf8)
        else {
            throw failure("workspace action words must be valid UTF-8")
        }
        return string
    }

    private static func failure(_ message: String) -> ConfigScriptError {
        ConfigScriptError(line: nil, message: message.prefix(1).uppercased() + message.dropFirst() + ".")
    }
}

extension WMController {
    func performConfigScriptWorkspace(
        _ request: borrowing ConfigScriptWorkspaceRequest, target: ConfigScriptTarget
    ) throws(ConfigScriptDispatchRefusal) -> ExternalCommandResult {
        if let refusal = configScriptAutomationRefusal(session: target.sessionID) { throw refusal }
        guard let id = activeWorkspace()?.id else {
            throw ConfigScriptDispatchRefusal(reason: "there is no strip to scroll")
        }
        return try niriLayoutHandler.scrollWorkspace(id, to: request.offset, animate: request.animate)
            ? .executed : .noChange
    }
}
