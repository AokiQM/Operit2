import type { Agent } from "./model.js";

export interface OwnedTerminal { sessionId: string; sessionName: string }

const SESSION_PREFIX = "super_admin_default_session_";
const OPEN_TOOL = "super_admin:terminal_open";
const CLOSE_TOOL = "super_admin:close";
const LEGACY_TOOL = /^super_admin:(bash|zsh|shell|powershell)$/;

/** Accepts only a super_admin default session name scoped to this exact child chat. */
function ownedSessionName(value: unknown, chatId: string): string | null {
  if (typeof value !== "string") return null;
  const suffix = "_" + chatId;
  if (!value.startsWith(SESSION_PREFIX) || !value.endsWith(suffix)) return null;
  const owner = value.slice(SESSION_PREFIX.length, value.length - suffix.length);
  if (owner === "" || owner.trim() !== owner) return null;
  return value;
}

/** Only foreground super_admin receipts identify the agent-scoped default sessions.
 * The host must independently compare both id and name and check idleness. */
export function ownedForegroundTerminals(agent: Agent): OwnedTerminal[] {
  const found = new Map<string, OwnedTerminal>();
  for (const message of agent.messages) for (const part of message.parts) {
    if (part.kind !== "tool_result" || part.attributes.status !== "success") continue;
    const toolName = part.toolName ?? "";
    if (toolName !== OPEN_TOOL && toolName !== CLOSE_TOOL && LEGACY_TOOL.exec(toolName) === null) continue;
    try {
      const value: unknown = JSON.parse(part.content);
      if (value === null || typeof value !== "object" || Array.isArray(value)) continue;
      const result = value as Record<string, unknown>;
      if (toolName === CLOSE_TOOL) {
        if (result.success === true && typeof result.sessionId === "string") found.delete(result.sessionId);
        continue;
      }
      if (typeof result.sessionId !== "string" || !result.sessionId || result.sessionId.trim() !== result.sessionId) continue;
      if (toolName === OPEN_TOOL) {
        const sessionName = ownedSessionName(result.sessionName, agent.chatId);
        if (sessionName === null) continue;
        found.set(result.sessionId, {sessionId: result.sessionId, sessionName});
        continue;
      }
      const legacy = LEGACY_TOOL.exec(toolName);
      if (legacy === null || result.background !== false || result.terminalType !== legacy[1]) continue;
      found.set(result.sessionId, {sessionId: result.sessionId, sessionName: `${SESSION_PREFIX}${legacy[1]}_${agent.chatId}`});
    } catch { /* Invalid or incomplete snapshots are never authority to close. */ }
  }
  return [...found.values()];
}
