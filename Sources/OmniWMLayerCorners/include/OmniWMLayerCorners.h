// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

NS_ASSUME_NONNULL_BEGIN

void omniwm_window_manager_begin_coordinator_capture(void) NS_SWIFT_MAIN_ACTOR;
void omniwm_window_manager_end_coordinator_capture(void) NS_SWIFT_MAIN_ACTOR;
BOOL omniwm_window_manager_order(NSWindow *window, NSWindowOrderingMode place, uint32_t otherWindowID) NS_SWIFT_MAIN_ACTOR;

NS_ASSUME_NONNULL_END
