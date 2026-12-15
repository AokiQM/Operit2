// Enforcement layer for plan mode.
//
// The original implementation only removed side-effecting tool names from the
// model-facing tool list and asked the model in the system prompt not to touch
// anything. A model that ignores the instruction, or that remembers a tool name
// from earlier turns, could still write files and execute commands.
//
// This module adds the missing enforcement: a `tool_call_intercept` hook that
// blocks the call in the host pipeline before it can run. It is deliberately
// default-deny. Anything that is not provably read-only is rejected, so a new
// tool added by a future release is blocked instead of silently leaking
// through a stale allow-list.

/** Tools that only read state and can never mutate the device or workspace. */
const PLAN_MODE_READ_ONLY_TOOLS = new Set([
  "read_file",
  "read_file_binary",
  "list_files",
  "file_info",
  "file_exists",
  "find_files",
  "grep_code",
  "search_files",
  "list_terminal_sessions",
  "get_terminal_info",
  "get_terminal_session_screen",
  "get_terminal_session_status",
  "get_device_info",
  "get_battery_status",
  "get_installed_packages",
  "get_running_apps",
  "get_current_activity",
  "read_system_setting",
  "read_environment_variable",
  "list_notifications",
  "get_location",
  "take_screenshot",
  "list_packages",
  "describe_tools",
  "list_memory",
  "read_memory",
  "list_skills",
  "read_skill",
  "list_mcp_servers",
  "list_models",
  "web_search",
  "visit_web",
  "download_file",
  "get_plan",
  "complete_plan",
]);

/** Package prefixes whose every tool is inspection-only. */
const PLAN_MODE_READ_ONLY_PREFIXES = [
  "plan_mode_tools:",
];

/**
 * Prefixes that are never allowed while planning, regardless of the tool name.
 * MCP servers and extension packages can expose arbitrary side effects, so the
 * default for them has to be refusal, not acceptance.
 */
const PLAN_MODE_DENIED_PREFIXES = [
  "mcp:",
  "mcp-",
];

/** Normalises `pkg:tool` into the bare tool name while remembering the package. */
function splitToolName(rawName: string): { bare: string; packageName: string } {
  const separator = rawName.lastIndexOf(":");
  if (separator < 0) {
    return { bare: rawName, packageName: "" };
  }
  return {
    bare: rawName.slice(separator + 1),
    packageName: rawName.slice(0, separator + 1),
  };
}

/** Reports whether a tool provably cannot change state. */
export function isPlanModeSafeToolName(rawName: string): boolean {
  const name = (rawName ?? "").trim();
  if (!name) {
    return false;
  }
  if (PLAN_MODE_DENIED_PREFIXES.some((prefix) => name.startsWith(prefix))) {
    return false;
  }
  const { bare } = splitToolName(name);
  if (PLAN_MODE_READ_ONLY_PREFIXES.some((prefix) => name.startsWith(prefix))) {
    return PLAN_MODE_READ_ONLY_TOOLS.has(bare);
  }
  return PLAN_MODE_READ_ONLY_TOOLS.has(name) || PLAN_MODE_READ_ONLY_TOOLS.has(bare);
}

/**
 * Keeps only provably read-only tools in the model-facing list.
 *
 * This is a convenience layer so the model is not tempted; the authoritative
 * rejection happens in `onToolCallIntercept`.
 */
export function filterPlanModeTools<T extends { name: string }>(availableTools: T[]): T[] {
  return availableTools.filter((tool) => isPlanModeSafeToolName(tool.name));
}

/**
 * Tools disabled by default in every chat, with or without plan mode.
 *
 * `grep_code` is disabled because some relays glue concurrent tool-call names
 * into one part, which aborts the whole stream with "A completed tool call
 * cannot change". Reads use `read_file`, edits use `edit_file`.
 */
const DEFAULT_DISABLED_TOOL_NAMES = new Set(["grep_code"]);

/** Reports whether a tool is disabled by default regardless of plan mode. */
export function isDefaultDisabledToolName(rawName: string): boolean {
  const name = (rawName ?? "").trim();
  if (!name) {
    return false;
  }
  const { bare } = splitToolName(name);
  return DEFAULT_DISABLED_TOOL_NAMES.has(name) || DEFAULT_DISABLED_TOOL_NAMES.has(bare);
}

/** Removes default-disabled tools from the model-facing tool list. */
export function filterDefaultDisabledTools<T extends { name: string }>(availableTools: T[]): T[] {
  return availableTools.filter((tool) => !isDefaultDisabledToolName(tool.name));
}

/** Builds the refusal reason shown to the model and to the user. */
export function planModeBlockReason(toolName: string, useEnglish: boolean): string {
  if (useEnglish) {
    return "Plan mode blocked " + toolName + ": planning must stay read-only. Finish the plan first, then start implementation to enable write and execute tools.";
  }
  return "计划模式已拦截 " + toolName + "：计划阶段只读，不允许产生任何副作用。请先完成计划，再开始实施以启用写入与执行工具。";
}
