// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension ShellDataFeed {

    func listenToMicrophone(_ listening: Bool) {
        guard listening else {
            microphone.onChange = nil
            microphone.setListening(false)
            data.microphone = nil
            return
        }
        microphone.onChange = { [weak self] value in
            guard let self, data.microphone != value else { return }
            data.microphone = value
            publish()
        }
        microphone.setListening(true)
        data.microphone = microphone.value
    }
}
