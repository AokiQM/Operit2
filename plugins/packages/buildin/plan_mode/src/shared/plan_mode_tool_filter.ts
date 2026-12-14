// The tool-list filter and the execution-time guard share one policy so they
// can never disagree. See `plan_mode_guard.ts` for the authoritative rules.
//
// Previous releases kept a hand-written block list here. A block list fails
// open: every tool it forgets stays usable, and any new tool added by a later
// release starts out allowed. The guard inverts that into default-deny.
import { filterPlanModeTools as filterWithGuard, isPlanModeSafeToolName } from "./plan_mode_guard.js";

/** Tests whether a tool name is allowed in planning mode. */
export function isPlanModeBlockedToolName(name: string): boolean {
  return !isPlanModeSafeToolName(name);
}

/** Removes side-effecting tools from the model-facing list while the chat is planning. */
export function filterPlanModeTools<T extends { name: string }>(availableTools: T[]): T[] {
  return filterWithGuard(availableTools);
}
