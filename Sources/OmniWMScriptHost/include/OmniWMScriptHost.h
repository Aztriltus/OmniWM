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

#define OMNI_WIRE_MAGIC 0x4F4D5731u
#define OMNI_WIRE_AUDIO 0x1u
#define OMNI_ACTION_HANDLER 0x80000000u
#define OMNI_ACTION_POPOUT 0x40000000u
#define OMNI_NODE_OPENS_POPOUT 0x1u
#define OMNI_NODE_MENU 0x2u
#define OMNI_NODE_PREVIEW 0x4u
#define OMNI_NODE_DRAG 0x8u
#define OMNI_NODE_DROP 0x100u
#define OMNI_NODE_SCROLL 0x200u
#define OMNI_NODE_ICON_WINDOW 0x400u
#define OMNI_NODE_ICON_PID 0x800u
#define OMNI_NODE_ICON_MASK 0xC00u
#define OMNI_NODE_MATERIAL_SHIFT 12u
#define OMNI_NODE_MATERIAL_MASK 0xF000u
#define OMNI_MATERIAL_POPOVER 7u
#define OMNI_MATERIAL_GLASS 8u
#define OMNI_MATERIAL_CLEAR 9u
#define OMNI_NODE_OPTION_BRIDGE 0x1u
#define OMNI_NODE_OPTION_MASK 0x2u
#define OMNI_NODE_OPTION_EVEN_ODD 0x4u
#define OMNI_NODE_OPTION_ATTACH 0x8u
#define OMNI_NODE_OPTION_LOOP_PAUSED 0x10u
#define OMNI_NODE_OPTION_TRAIL 0x20u
#define OMNI_NODE_OPTION_AUDIO 0x40u
#define OMNI_NODE_OPTION_NO_FOCUS_RING 0x80u
#define OMNI_NODE_BEHAVIOR_DECORATIVE 0x1u
#define OMNI_NODE_BEHAVIOR_GLASS_HIT_DISABLED 0x20u
#define OMNI_NODE_BEHAVIOR_GLASS_GRADIENT 0x40u
#define OMNI_NODE_BEHAVIOR_GLASS_FIXED_RADIUS 0x80u
#define OMNI_NODE_BEHAVIOR_INPUT_READ_ONLY 0x100u
#define OMNI_NODE_BEHAVIOR_INPUT_NO_WRAP 0x200u
#define OMNI_NODE_MARQUEE 0x400u
#define OMNI_NODE_ALIGN_SHIFT 4u
#define OMNI_NODE_ALIGN_MASK 0xF0u
#define OMNI_ACTION_HISTORY 4u
#define OMNI_STYLE_BASE_MASK 0x7u
#define OMNI_STYLE_WEIGHT_SHIFT 3u
#define OMNI_STYLE_WEIGHT_MASK 0x78u
#define OMNI_STYLE_FILLED 0x80u
#define OMNI_STYLE_QUARTER 0x100u
#define OMNI_STYLE_FONT_SHIFT 9u
#define OMNI_STYLE_FONT_MASK 0xFE00u
#define OMNI_STYLE_FONT_CUSTOM 1u
#define OMNI_FONT_NAME_LIMIT 255u
#define OMNI_GLASS_SHAPE_LIMIT 64u
#define OMNI_STYLE_SIZE_SHIFT 16u

#define OMNI_CONFIG_DECLARATION_LIMIT 4096u
#define OMNI_CONFIG_BYTE_LIMIT 1048576u

typedef struct omni_config_span {
    const char *data;
    size_t length;
} omni_config_span;

#define OMNI_CONFIG_MAX_SAFE_INTEGER 9007199254740991ULL

typedef struct omni_config_word {
    omni_config_span text;
    uint64_t selector;
} omni_config_word;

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

#define OMNI_CONFIG_MODULE_LIMIT 64u
#define OMNI_CONFIG_ERROR_CAPACITY 1024u
#define OMNI_CONFIG_COMMAND_LIMIT 64u
#define OMNI_CONFIG_LAUNCH_JOB_LIMIT 4u
#define OMNI_CONFIG_ARGC_LIMIT 64u
#define OMNI_CONFIG_GATHER_LIMIT 64u
#define OMNI_CONFIG_RULE_PASS_THROUGH_LIMIT 64u
#define OMNI_CONFIG_RULE_CHORD_BYTE_LIMIT 256u
#define OMNI_CONFIG_PLACEMENT_LIMIT 32u
#define OMNI_CONFIG_PLACEMENT_NAME_BYTE_LIMIT 255u
#define OMNI_CONFIG_PLACEMENT_COLUMN_COUNT_LIMIT 2147483647
#define OMNI_CONFIG_ARG_BYTE_LIMIT 4096u
#define OMNI_CONFIG_ARGV_BYTE_LIMIT 32768u
#define OMNI_CONFIG_BUNDLE_BYTE_LIMIT 255u
#define OMNI_CONFIG_NOTICE_BYTE_LIMIT 512u
#define OMNI_CONFIG_TIMER_LIMIT 16u
#define OMNI_CONFIG_TIMER_MINIMUM_SECONDS 1u
#define OMNI_CONFIG_READ_WORKSPACE_WINDOWS 1u
#define OMNI_CONFIG_READ_WINDOWS 2u
#define OMNI_CONFIG_READ_WORKSPACES 4u
#define OMNI_CONFIG_READ_MONITORS 8u
#define OMNI_CONFIG_READ_PLACEMENT 16u
#define OMNI_CONFIG_READ_FOCUS_TARGET 32u
#define OMNI_CONFIG_READ_LISTS 63u
#define OMNI_CONFIG_READ_FRAME_SHIFT 6u
#define OMNI_CONFIG_READ_WORKSPACE_WINDOW_FRAMES 64u
#define OMNI_CONFIG_READ_WINDOW_FRAMES 128u
#define OMNI_CONFIG_READ_MONITOR_FRAMES 512u
#define OMNI_CONFIG_READ_DWINDLE 4096u
#define OMNI_CONFIG_READ_COLUMN_SHIFT 13u
#define OMNI_CONFIG_READ_WORKSPACE_WINDOW_COLUMNS 8192u
#define OMNI_CONFIG_READ_WINDOW_COLUMNS 16384u

#define OMNI_CONFIG_READ_DETAIL_SHIFT 16u
#define OMNI_CONFIG_READ_WORKSPACE_WINDOW_DETAILS (1u << 16)
#define OMNI_CONFIG_READ_WINDOW_DETAILS (1u << 17)
#define OMNI_CONFIG_READ_WORKSPACE_DETAILS (1u << 18)
#define OMNI_CONFIG_READ_MONITOR_DETAILS (1u << 19)
#define OMNI_CONFIG_READ_APPS (1u << 20)
#define OMNI_CONFIG_READ_RULES (1u << 22)
#define OMNI_CONFIG_READ_MARKS (1u << 24)

#define OMNI_CONFIG_SECTION_TRUNCATED 1u
#define OMNI_CONFIG_SECTION_FRAMES 2u
#define OMNI_CONFIG_SECTION_COLUMNS 4u
#define OMNI_CONFIG_SECTION_DETAILS 8u
#define OMNI_CONFIG_SECTION_DETAILS_TRUNCATED 16u
#define OMNI_CONFIG_FRAME_PRESENT 1u

#define OMNI_CONFIG_WINDOW_FLOATING 1u
#define OMNI_CONFIG_WINDOW_FULLSCREEN 2u
#define OMNI_CONFIG_WINDOW_MINIMIZED 4u
#define OMNI_CONFIG_WINDOW_NATIVE_FULLSCREEN 8u

#define OMNI_CONFIG_DETAIL_VISIBLE 1u
#define OMNI_CONFIG_DETAIL_APP_HIDDEN 2u
#define OMNI_CONFIG_DETAIL_NATIVE_FULLSCREEN 4u
#define OMNI_CONFIG_DETAIL_FORCE_TILE 8u
#define OMNI_CONFIG_DETAIL_FORCE_FLOAT 16u
#define OMNI_CONFIG_DETAIL_HIDDEN_SHIFT 5u
#define OMNI_CONFIG_DETAIL_WORKSPACE_INACTIVE 1u
#define OMNI_CONFIG_DETAIL_TAB_INACTIVE 2u
#define OMNI_CONFIG_DETAIL_LAYOUT_TRANSIENT 3u
#define OMNI_CONFIG_DETAIL_SCRATCHPAD 4u

#define OMNI_CONFIG_WORKSPACE_DETAIL_FOCUSED 1u
#define OMNI_CONFIG_WORKSPACE_DETAIL_VISIBLE 2u
#define OMNI_CONFIG_WORKSPACE_DETAIL_CURRENT 4u
#define OMNI_CONFIG_WORKSPACE_DETAIL_DWINDLE 8u
#define OMNI_CONFIG_WORKSPACE_DETAIL_COLUMNS 16u
#define OMNI_CONFIG_COLUMN_TABBED 1u
#define OMNI_CONFIG_COLUMN_VIEWPORT_SHIFT 1u
#define OMNI_CONFIG_COLUMN_VIEWPORT_BEFORE 0u
#define OMNI_CONFIG_COLUMN_VIEWPORT_INTERSECTING 1u
#define OMNI_CONFIG_COLUMN_VIEWPORT_AFTER 2u

#define OMNI_CONFIG_MONITOR_DETAIL_MAIN 1u
#define OMNI_CONFIG_MONITOR_DETAIL_CURRENT 2u
#define OMNI_CONFIG_MONITOR_DETAIL_HAS_NOTCH 4u
#define OMNI_CONFIG_MONITOR_DETAIL_NOTCH 8u
#define OMNI_CONFIG_MONITOR_DETAIL_VERTICAL 16u
#define OMNI_CONFIG_MONITOR_DETAIL_FULLSCREEN_OUTER_GAPS 32u

#define OMNI_CONFIG_PLACEMENT_COLUMN 1u
#define OMNI_CONFIG_PLACEMENT_VERTICAL 2u

#define OMNI_CONFIG_FOCUS_TARGET_NATIVE_FULLSCREEN 1u

#define OMNI_CONFIG_SECTION_DWINDLE 64u
#define OMNI_CONFIG_SECTION_MARKS 65u
#define OMNI_CONFIG_SECTION_APPS 66u
#define OMNI_CONFIG_SECTION_RULES 67u
#define OMNI_CONFIG_RULE_ASSIGN_ALL_PRESENT 1u
#define OMNI_CONFIG_RULE_ASSIGN_ALL 2u
#define OMNI_CONFIG_RULE_INITIAL_SPAN 4u
#define OMNI_CONFIG_RULE_MIN_WIDTH 8u
#define OMNI_CONFIG_RULE_MIN_HEIGHT 16u
#define OMNI_CONFIG_RULE_SCRATCHPAD 32u
#define OMNI_CONFIG_RULE_VALID 64u
#define OMNI_CONFIG_RULE_PASS_THROUGH 128u
#define OMNI_CONFIG_DWINDLE_SPLIT 0u
#define OMNI_CONFIG_DWINDLE_LEAF 1u
#define OMNI_CONFIG_DWINDLE_HORIZONTAL 0u
#define OMNI_CONFIG_DWINDLE_VERTICAL 1u
#define OMNI_CONFIG_DWINDLE_LEFT 1u
#define OMNI_CONFIG_DWINDLE_RIGHT 2u
#define OMNI_CONFIG_DWINDLE_UP 3u
#define OMNI_CONFIG_DWINDLE_DOWN 4u
#define OMNI_CONFIG_DWINDLE_MEMBER_LIMIT 256u

#define OMNI_CONFIG_STORE_STRING_LIMIT 4096u
#define OMNI_CONFIG_STORE_KEY_LENGTH 64u
#define OMNI_CONFIG_STORE_LIST_LIMIT 64u
#define OMNI_CONFIG_STORE_DEPTH_LIMIT 8u
#define OMNI_CONFIG_STORE_BYTE_LIMIT 65536u
#define OMNI_CONFIG_STORE_WIRE_LIMIT 327680u
#define OMNI_CONFIG_STORE_WRITE_LIMIT 64u

#define OMNI_CONFIG_STORE_FALSE 1u
#define OMNI_CONFIG_STORE_TRUE 2u
#define OMNI_CONFIG_STORE_NUMBER 3u
#define OMNI_CONFIG_STORE_STRING 4u
#define OMNI_CONFIG_STORE_LIST 5u
#define OMNI_CONFIG_STORE_TABLE 6u

typedef struct omni_config_vm omni_config_vm;

typedef struct omni_config_timer {
    uint32_t callback_id;
    bool repeats;
    double seconds;
    uint32_t reads;
    double first_seconds;
} omni_config_timer;

typedef struct omni_config_rect {
    double x, y, width, height;
    bool present;
} omni_config_rect;

typedef enum omni_config_edge_kind {
    OMNI_EDGE_WORKSPACE, OMNI_EDGE_MONITOR, OMNI_EDGE_GEOMETRY, OMNI_WINDOW_TITLE,
    OMNI_WINDOW_MINIMIZED, OMNI_WINDOW_FULLSCREEN, OMNI_WINDOW_FLOATING,
    OMNI_EDGE_MISSED, OMNI_EDGE_APPEARANCE
} omni_config_edge_kind;

typedef struct omni_config_edge {
    omni_config_edge_kind kind;
    bool flag;
    uint64_t missed;
    omni_config_span id, name, previous_id, previous_name;
    omni_config_rect frame, previous_frame, visible_frame, previous_visible_frame;
} omni_config_edge;

typedef struct omni_config_trigger {
    omni_config_span id;
    omni_config_span bundle_id;
    omni_config_span name;
    omni_config_span layout;
    const omni_config_edge *edge;
    omni_config_span snapshot;
} omni_config_trigger;

typedef struct omni_config_launch_result {
    omni_config_span status, standard_output, standard_error, error;
    int32_t code, signal;
    bool has_code, has_signal, stdout_truncated, stderr_truncated;
} omni_config_launch_result;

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

typedef enum omni_config_value_kind {
    OMNI_CONFIG_STRING,
    OMNI_CONFIG_NUMBER,
    OMNI_CONFIG_BOOLEAN
} omni_config_value_kind;

typedef struct omni_config_field {
    omni_config_span name;
    omni_config_value_kind kind;
    omni_config_span string_value;
    double number_value;
    bool bool_value;
} omni_config_field;

typedef struct omni_config_workspace_request {
    omni_config_span action;
    omni_config_field target;
    omni_config_field argument;
    bool has_argument;
    const omni_config_field *options;
    size_t option_count;
} omni_config_workspace_request;

typedef enum omni_config_effect_kind {
    OMNI_CONFIG_OPEN_APP,
    OMNI_CONFIG_RUN_PROGRAM,
    OMNI_CONFIG_SHOW_NOTICE
} omni_config_effect_kind;

typedef struct omni_config_dwindle_node {
    uint8_t kind;
    uint8_t orientation;
    double ratio;
    uint16_t first_member;
    uint16_t member_count;
    uint16_t active;
} omni_config_dwindle_node;

typedef struct omni_config_dwindle_tree {
    omni_config_span workspace_id;
    omni_config_span revision;
    uint8_t preselect;
    const omni_config_dwindle_node *nodes;
    size_t node_count;
    const omni_config_span *members;
    size_t member_count;
} omni_config_dwindle_tree;

typedef enum omni_config_batch_action {
    OMNI_CONFIG_BATCH_MOVE_TO_WORKSPACE,
    OMNI_CONFIG_BATCH_PLACE_IN_OWN_COLUMN
} omni_config_batch_action;

typedef struct omni_config_batch_row {
    omni_config_batch_action action;
    omni_config_span window_id;
    omni_config_span from_workspace_id;
    omni_config_span workspace_id;
    uint64_t slot;
} omni_config_batch_row;

typedef struct omni_config_store_read {
    char *bytes;
    size_t capacity;
    size_t size;
} omni_config_store_read;

typedef struct omni_config_store_callbacks {
    bool (*get)(void *context, omni_config_span key, omni_config_store_read *read, char *error, size_t capacity);
    bool (*set)(void *context, omni_config_span key, omni_config_span value,
        omni_config_location location, char *error, size_t capacity);
    bool (*clear)(void *context, const omni_config_span *key, omni_config_location location, char *error,
        size_t capacity);
} omni_config_store_callbacks;

typedef bool (*omni_config_rule_apply_callback)(void *context, const omni_config_field *target,
    omni_config_location location, char *error, size_t capacity);

typedef struct omni_config_binding_options {
    omni_config_span mode_key;
    omni_config_span mode;
    uint32_t reads;
    bool repeat_while_held;
    bool on_release;
} omni_config_binding_options;

typedef struct omni_config_filter_values {
    const omni_config_span *words;
    size_t count;
} omni_config_filter_values;

typedef struct omni_config_event_filter {
    omni_config_filter_values bundle_id, workspace, monitor;
} omni_config_event_filter;

typedef struct omni_config_named_function_options {
    uint32_t reads;
    const omni_config_event_filter *filter;
} omni_config_named_function_options;

typedef bool (*omni_config_launch_capture_callback)(void *context, const omni_config_span *words, size_t count,
    uint32_t callback_id, uint32_t reads, omni_config_location location, char *error, size_t capacity);

typedef bool (*omni_config_batch_callback)(void *context, const omni_config_batch_row *rows, size_t count,
    omni_config_location location, char *error, size_t capacity);

typedef enum omni_config_niri_placement_kind {
    OMNI_CONFIG_NIRI_PLACEMENT_DEFAULT = 0,
    OMNI_CONFIG_NIRI_PLACEMENT_OWN_COLUMN,
    OMNI_CONFIG_NIRI_PLACEMENT_FOCUSED_TAB
} omni_config_niri_placement_kind;

typedef struct omni_config_niri_placement {
    omni_config_niri_placement_kind kind;
    bool tabbed;
} omni_config_niri_placement;

typedef struct omni_config_placement_policy {
    omni_config_span match_bundle_id;
    omni_config_span match_workspace;
    omni_config_span match_display;
    omni_config_span workspace;
    bool has_niri;
    omni_config_niri_placement otherwise;
    int32_t at_column_count;
    omni_config_niri_placement at_count_action;
} omni_config_placement_policy;

typedef bool (*omni_config_placement_callback)(void *context, const omni_config_placement_policy *policy);

typedef struct omni_config_callbacks {
    bool (*resolve)(void *context, uint16_t group, const omni_config_word *words, size_t count,
        omni_config_location location, uint32_t *action_id, char *error, size_t capacity);
    bool (*bind)(void *context, omni_config_span chord, uint32_t action_id, omni_config_binding_options options,
        omni_config_location location, char *error, size_t capacity);
    omni_read_module read_module;
    bool (*rule)(void *context, const omni_config_field *fields, size_t count,
        const omni_config_span *pass_through, size_t pass_through_count,
        omni_config_location location, char *error, size_t capacity);
    bool (*bind_function)(void *context, omni_config_span chord, uint32_t callback_id, omni_config_binding_options options,
        omni_config_location location, char *error, size_t capacity);
    bool (*dispatch)(void *context, uint32_t action_id, omni_config_location location, char *error, size_t capacity);
    void (*log)(void *context, omni_config_span message, omni_config_location location);
    bool (*named_function)(void *context, bool is_event, omni_config_span name, uint32_t callback_id,
        omni_config_named_function_options options, omni_config_location location, char *error, size_t capacity);
    bool (*effect)(void *context, omni_config_effect_kind kind, const omni_config_span *words, size_t count,
        omni_config_location location, uint32_t *action_id, char *error, size_t capacity);
    bool (*window)(void *context, const omni_config_span *words, size_t count, uint64_t selector,
        const omni_config_field *destination, size_t destination_count, omni_config_location location,
        char *error, size_t capacity);
    bool (*mark)(void *context, omni_config_span action, omni_config_span name,
        omni_config_location location, char *error, size_t capacity);
    bool (*workspace)(void *context, const omni_config_workspace_request *request, omni_config_location location,
        char *error, size_t capacity);
    omni_config_rule_apply_callback rule_apply;
    bool (*dwindle)(void *context, const omni_config_dwindle_tree *tree, omni_config_location location, char *error,
        size_t capacity);
    bool (*mode)(void *context, omni_config_span name, bool one_shot, omni_config_location location,
        uint32_t *action_id, char *error, size_t capacity);
    omni_config_store_callbacks store;
    omni_config_launch_capture_callback launch_capture;
    omni_config_batch_callback batch;
    omni_config_placement_callback placement;
} omni_config_callbacks;

typedef struct omni_config_stats {
    size_t peak_bytes;
    omni_config_location location;
    uint32_t module_executions;
    uint32_t cancelled_timers;
    uint32_t created_timers;
    uint32_t rearmed_timers;
    uint64_t allocations;
    bool store_used;
    bool launches_staged;
} omni_config_stats;

omni_status omni_config_evaluate(const char *chunk_name, omni_config_span source,
    size_t heap_limit, uint64_t cpu_budget_ns, const omni_config_callbacks *callbacks,
    void *context, omni_config_stats *stats, char *error, size_t error_capacity) OMNI_NOEXCEPT;
omni_status omni_config_load(const char *chunk_name, omni_config_span source,
    size_t heap_limit, uint64_t cpu_budget_ns, const omni_config_callbacks *callbacks,
    void *context, omni_config_stats *stats, char *error, size_t error_capacity, omni_config_vm **resident) OMNI_NOEXCEPT;
omni_status omni_config_invoke(omni_config_vm *resident, uint32_t callback_id, omni_config_trigger trigger,
    uint64_t cpu_budget_ns, void *context, omni_config_stats *stats, char *error, size_t error_capacity) OMNI_NOEXCEPT;
omni_status omni_config_invoke_launch_result(omni_config_vm *resident, uint32_t callback_id, omni_config_trigger trigger,
    const omni_config_launch_result *result, uint64_t cpu_budget_ns, void *context, omni_config_stats *stats,
    char *error, size_t error_capacity) OMNI_NOEXCEPT;
bool omni_config_has_launches(const omni_config_vm *resident) OMNI_NOEXCEPT;
void omni_config_finish_launches(omni_config_vm *resident, bool commit) OMNI_NOEXCEPT;
void omni_config_release_launch(omni_config_vm *resident, uint32_t callback_id) OMNI_NOEXCEPT;
void omni_config_clear_launches(omni_config_vm *resident) OMNI_NOEXCEPT;
void omni_config_destroy(omni_config_vm *resident) OMNI_NOEXCEPT;
const omni_config_timer *omni_config_timer_at(const omni_config_vm *resident, uint32_t slot) OMNI_NOEXCEPT;
double omni_config_timer_rearm(const omni_config_vm *resident, uint32_t slot) OMNI_NOEXCEPT;
void omni_config_finish_timers(omni_config_vm *resident, uint32_t mask, bool commit) OMNI_NOEXCEPT;
void omni_config_release_timer(omni_config_vm *resident, uint32_t callback_id) OMNI_NOEXCEPT;
uint64_t omni_config_live_vm_count(void) OMNI_NOEXCEPT;
uint64_t omni_config_vm_entry_count(void) OMNI_NOEXCEPT;

#ifdef __cplusplus
}
#endif

#endif
