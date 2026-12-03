// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

#include "ScriptHostInternal.h"
#include "OmniWMLuauCommon.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <new>
#include <string>
#include <string_view>
#include <time.h>
#include <unordered_map>

namespace {

using omni_detail::ScriptRuntime;

constexpr uint64_t unboundedBudget = UINT64_MAX / 2;
constexpr uint64_t maximumArm = 3600ull * 1000000000ull;

void budgetHook(lua_State *L, int gc);

dispatch_queue_t watchdogQueue() {
    static dispatch_queue_t queue = dispatch_queue_create_with_target(
        "omniwm.script.watchdog",
        DISPATCH_QUEUE_SERIAL,
        dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0)
    );
    return queue;
}

void watchdogFired(void *context) {
    auto *vm = static_cast<ScriptRuntime *>(context);
    vm->pending.store(true, std::memory_order_release);
    std::atomic_thread_fence(std::memory_order_seq_cst);
    __atomic_store_n(&lua_callbacks(vm->main)->interrupt, budgetHook, __ATOMIC_RELAXED);
}

void armWatchdog(ScriptRuntime *vm, uint64_t afterNanoseconds) {
    dispatch_source_set_timer(
        vm->timer,
        dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(std::min(afterNanoseconds, maximumArm))),
        DISPATCH_TIME_FOREVER,
        0
    );
}

void disarmWatchdog(ScriptRuntime *vm) {
    dispatch_source_set_timer(vm->timer, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
}

[[noreturn]] void raiseBudget(lua_State *L) {
    luaL_error(L, "script exceeded its CPU budget");
}

void budgetHook(lua_State *L, int gc) {
    if (gc >= 0) {
        return;
    }
    void *context;
    lua_getallocf(L, &context);
    auto *vm = static_cast<ScriptRuntime *>(context);
    if (vm == nullptr || !vm->inCall) {
        return;
    }
    if (vm->latched) {
        raiseBudget(L);
    }
    if (!vm->pending.exchange(false, std::memory_order_acq_rel)) {
        return;
    }
    uint64_t used = omni_detail::threadCPU() - vm->callStartCPU;
    if (used > vm->budget) {
        vm->latched = true;
        raiseBudget(L);
    }
    __atomic_store_n(&lua_callbacks(L)->interrupt, nullptr, __ATOMIC_RELAXED);
    std::atomic_thread_fence(std::memory_order_seq_cst);
    armWatchdog(vm, vm->budget - used);
}

void enableLuauFlags() {
    static std::once_flag once;
    std::call_once(once, [] {
        static const char *const enabled[] = {
            "LuauTableMoveTimeoutFix", "LuauCompileTableFoldFix", "LuauGcHeapShrinkFix", "LuauTableRobustOom",
            "LuauNewPointerEncode",
        };
        for (Luau::FValue<bool> *flag = Luau::FValue<bool>::list; flag != nullptr; flag = flag->next) {
            for (const char *name : enabled) {
                if (std::strcmp(flag->name, name) == 0) {
                    flag->value = true;
                }
            }
        }
    });
}

template <bool trackPeak>
void *allocate(void *ud, void *ptr, size_t oldSize, size_t newSize) {
    auto *vm = static_cast<ScriptRuntime *>(ud);
    if (newSize == 0) {
        std::free(ptr);
        vm->used -= oldSize;
        return nullptr;
    }
    if (newSize > oldSize && newSize - oldSize > vm->limit - vm->used) {
        return nullptr;
    }
    void *result = std::realloc(ptr, newSize);
    if (result != nullptr) {
        vm->used = vm->used - oldSize + newSize;
        if constexpr (trackPeak) {
            vm->peak = std::max(vm->peak, vm->used);
            vm->allocations++;
        }
    }
    return result;
}

}

namespace omni_detail {

lua_State *openRuntime(ScriptRuntime &vm, size_t limit, void *userdata, bool trackPeak) {
    enableLuauFlags();
    vm.limit = limit;
    vm.main = lua_newstate(trackPeak ? allocate<true> : allocate<false>, &vm);
    if (vm.main != nullptr) {
        uint64_t key[4];
        arc4random_buf(key, sizeof key);
        lua_setpointerencodekey(vm.main, key[0], key[1], key[2], key[3]);
        lua_callbacks(vm.main)->userdata = userdata;
    }
    return vm.main;
}

void sandboxRuntime(ScriptRuntime &vm) {
    luaL_sandbox(vm.main);
    vm.thread = lua_newthread(vm.main);
    luaL_sandboxthread(vm.thread);
    vm.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT, watchdogQueue());
    if (vm.timer == nullptr) {
        throw std::bad_alloc();
    }
    dispatch_set_context(vm.timer, &vm);
    dispatch_source_set_event_handler_f(vm.timer, watchdogFired);
    disarmWatchdog(&vm);
    dispatch_activate(vm.timer);
}

void closeRuntime(ScriptRuntime &vm) noexcept {
    if (vm.timer != nullptr) {
        dispatch_source_cancel(vm.timer);
        dispatch_sync_f(watchdogQueue(), nullptr, [](void *) {});
        dispatch_release(vm.timer);
    }
    if (vm.main != nullptr) {
        try {
            lua_close(vm.main);
        } catch (...) {
        }
    }
}

lua_CompileOptions scriptCompileOptions() {
    static const char *const mutableGlobals[] = {"omniwm", nullptr};
    lua_CompileOptions options{};
    options.optimizationLevel = 1;
    options.debugLevel = 1;
    options.mutableGlobals = mutableGlobals;
    return options;
}

uint64_t threadCPU() noexcept {
    return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
}

void copyMessage(const char *message, char *error, size_t capacity) {
    if (error == nullptr || capacity == 0) {
        return;
    }
    std::strncpy(error, message != nullptr ? message : "(no message)", capacity - 1);
    error[capacity - 1] = '\0';
}

void copyValueMessage(lua_State *L, int index, char *error, size_t capacity) {
    switch (lua_type(L, index)) {
    case LUA_TSTRING:
        copyMessage(lua_tostring(L, index), error, capacity);
        break;
    case LUA_TNUMBER: {
        char buffer[64];
        std::snprintf(buffer, sizeof buffer, "%.17g", lua_tonumber(L, index));
        copyMessage(buffer, error, capacity);
        break;
    }
    default:
        copyMessage("(non-string error)", error, capacity);
        break;
    }
}

CallScope::CallScope(ScriptRuntime *vm, uint64_t budget) : vm(vm) {
    uint64_t start = threadCPU();
    vm->pending.store(false, std::memory_order_release);
    __atomic_store_n(&lua_callbacks(vm->main)->interrupt, nullptr, __ATOMIC_RELAXED);
    if (budget != 0) {
        armWatchdog(vm, budget);
    }
    vm->latched = false;
    vm->budget = budget == 0 ? unboundedBudget : budget;
    vm->callStartCPU = start;
    vm->inCall = true;
}

CallScope::~CallScope() {
    disarmWatchdog(vm);
    vm->lastCallCPU = threadCPU() - vm->callStartCPU;
    vm->inCall = false;
    vm->pending.store(false, std::memory_order_release);
    __atomic_store_n(&lua_callbacks(vm->main)->interrupt, nullptr, __ATOMIC_RELAXED);
}

omni_status enforceBudget(ScriptRuntime *vm, omni_status status, char *error, size_t capacity) {
    if (status != OMNI_OK || vm->lastCallCPU <= vm->budget) {
        return status;
    }
    copyMessage("script exceeded its CPU budget", error, capacity);
    return OMNI_ERR_TIMEOUT;
}

omni_status finish(ScriptRuntime *vm, lua_State *L, int status, char *error, size_t capacity) {
    if (vm->latched) {
        copyValueMessage(L, -1, error, capacity);
        lua_settop(L, 0);
        return OMNI_ERR_TIMEOUT;
    }
    if (status == LUA_OK) {
        return OMNI_OK;
    }
    copyValueMessage(L, -1, error, capacity);
    lua_settop(L, 0);
    if (status == LUA_ERRMEM) {
        lua_gc(vm->main, LUA_GCCOLLECT, 0);
        return OMNI_ERR_MEMORY;
    }
    return OMNI_ERR_RUNTIME;
}

}
