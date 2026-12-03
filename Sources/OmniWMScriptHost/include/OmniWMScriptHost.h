// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

#ifndef OMNIWM_SCRIPT_HOST_H
#define OMNIWM_SCRIPT_HOST_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
#define OMNI_NOEXCEPT noexcept
extern "C" {
#else
#define OMNI_NOEXCEPT
#endif

typedef enum omni_status {
    OMNI_OK = 0,
    OMNI_ERR_COMPILE = 1,
    OMNI_ERR_RUNTIME = 2,
    OMNI_ERR_MEMORY = 3,
    OMNI_ERR_TIMEOUT = 4,
    OMNI_ERR_REENTRANT = 5,
    OMNI_ERR_INTERNAL = 6,
    OMNI_ERR_COMPONENT = 7,
    OMNI_ERR_STALE_ACTION = 8,
    OMNI_ERR_RELOAD_REQUIRED = 9
} omni_status;

#define OMNI_CONFIG_DECLARATION_LIMIT 4096u
#define OMNI_CONFIG_BYTE_LIMIT 1048576u
#define OMNI_CONFIG_MODULE_LIMIT 64u
#define OMNI_CONFIG_ERROR_CAPACITY 1024u

typedef struct omni_config_span {
    const char *data;
    size_t length;
} omni_config_span;

typedef uint32_t (*omni_settings_field)(void *context, uint32_t parent, omni_config_span key,
    size_t begin, size_t end, uint32_t line, bool literal, bool record);
typedef void (*omni_settings_formula)(void *context, uint32_t field, size_t begin, size_t end, uint32_t line);
typedef struct omni_settings_item {
    omni_config_span key;
    size_t begin, value_begin, end, separator;
    size_t list_position, index_begin, index_end;
} omni_settings_item;
typedef void (*omni_settings_constructor)(void *context, uint32_t field, size_t begin, size_t end,
    const omni_settings_item *items, size_t count);
typedef void (*omni_settings_comment)(void *context, size_t begin, size_t end);
typedef void (*omni_settings_return_site)(void *context, size_t begin, size_t end, uint32_t line, size_t insertion);
typedef void (*omni_settings_table)(void *context, const uint8_t *json, size_t length);

typedef struct omni_config_location {
    uint32_t source_id;
    int line;
} omni_config_location;

typedef struct omni_config_module {
    uint32_t id;
    omni_config_span name;
    omni_config_span source;
} omni_config_module;

typedef bool (*omni_read_module)(void *context, uint32_t requester, omni_config_span spec,
    omni_config_module *module, char *error, size_t capacity);

omni_status omni_settings_evaluate(const char *filename, omni_config_span source, size_t heap_limit, uint64_t budget,
    void *context, omni_settings_field field, omni_settings_formula formula, omni_settings_constructor constructor,
    omni_settings_comment comment, omni_settings_return_site return_site,
    omni_settings_table table, omni_read_module read_module, omni_config_location *site, char *error, size_t capacity) OMNI_NOEXCEPT;

#define OMNI_NATIVE_BUDGET_INTERVAL 4096u

void omni_native_budget_expire_next_check(void) OMNI_NOEXCEPT;
bool omni_native_budget_cancel_expiry(void) OMNI_NOEXCEPT;

#ifdef __cplusplus
}
#endif

#endif
