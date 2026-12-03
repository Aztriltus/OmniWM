// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension IPCJSONWriter {
    mutating func value(_ value: borrowing IPCErrorCode) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCResponseKind) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCResultKind) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCPingResult) throws {
        begin(123)
        var first = true
        self.key("message", &first)
        try self.value(value.message)
        end(125)
    }

    mutating func value(_ value: borrowing IPCVersionResult) throws {
        begin(123)
        var first = true
        if let fieldValue = value.appVersion {
            self.key("appVersion", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.buildConfiguration {
            self.key("buildConfiguration", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.executableSHA256 {
            self.key("executableSHA256", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.gitHash {
            self.key("gitHash", &first)
            try self.value(fieldValue)
        }
        self.key("protocolVersion", &first)
        try self.value(value.protocolVersion)
        end(125)
    }

    mutating func value(_ value: borrowing IPCCaptureProfile) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCCaptureArtifact) throws {
        begin(123)
        var first = true
        self.key("endedAt", &first)
        try self.value(value.endedAt)
        self.key("path", &first)
        try self.value(value.path)
        self.key("profile", &first)
        try self.value(value.profile)
        self.key("startedAt", &first)
        try self.value(value.startedAt)
        end(125)
    }

    mutating func value(_ value: borrowing IPCCapturePhase) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCCaptureResult) throws {
        begin(123)
        var first = true
        if let fieldValue = value.failureReason {
            self.key("failureReason", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.lastArtifact {
            self.key("lastArtifact", &first)
            try self.value(fieldValue)
        }
        self.key("phase", &first)
        try self.value(value.phase)
        if let fieldValue = value.profile {
            self.key("profile", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.startedAt {
            self.key("startedAt", &first)
            try self.value(fieldValue)
        }
        end(125)
    }
}
