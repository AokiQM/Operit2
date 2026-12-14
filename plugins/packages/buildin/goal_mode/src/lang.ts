/** User-facing strings per locale. Chinese is authoritative; unknown locales fall back to English. */
const zh = {
  goalInProgress: "目标进行中",
  goalPaused: "目标已暂停",
  goalCompleted: "目标已完成",
  pauseGoal: "暂停目标",
  resumeGoal: "继续目标",
  clearGoal: "清除目标",
  modeNormal: "标准模式",
  modeAuto: "自动续跑",
  modeSwitchToAuto: "切换到自动续跑（完成一轮后直接继续，不做二次审查）",
  modeSwitchToNormal: "切换到标准模式（每轮由独立审查判断是否完成）",
  autoTurnsUsed: "自动续跑次数",
  collapseGoal: "收起目标",
  expandGoal: "展开目标",
};

type Messages = { [K in keyof typeof zh]: string };

const en: Messages = {
  goalInProgress: "Goal in progress",
  goalPaused: "Goal paused",
  goalCompleted: "Goal completed",
  pauseGoal: "Pause goal",
  resumeGoal: "Resume goal",
  clearGoal: "Clear goal",
  modeNormal: "Standard",
  modeAuto: "Auto-continue",
  modeSwitchToAuto: "Switch to auto-continue (keep going after each turn, no reviewer)",
  modeSwitchToNormal: "Switch to standard (a separate reviewer decides completion)",
  autoTurnsUsed: "Auto-continue turns",
  collapseGoal: "Collapse goal",
  expandGoal: "Expand goal",
};

const ru: Messages = {
  goalInProgress: "Цель выполняется",
  goalPaused: "Цель приостановлена",
  goalCompleted: "Цель достигнута",
  pauseGoal: "Приостановить",
  resumeGoal: "Продолжить",
  clearGoal: "Убрать цель",
  modeNormal: "Стандартный",
  modeAuto: "Автопродолжение",
  modeSwitchToAuto: "Переключить на автопродолжение (без отдельной проверки)",
  modeSwitchToNormal: "Переключить на стандартный режим (проверку выполняет отдельная модель)",
  autoTurnsUsed: "Автопродолжений",
  collapseGoal: "Свернуть цель",
  expandGoal: "Развернуть цель",
};

const messages: Record<string, Messages> = { zh, en, ru };

/** Resolves a host locale tag to its dictionary, falling back to English. */
export function lang(locale: string): Messages {
  const code = (locale || "").trim().toLowerCase().replace(/_/g, "-");
  return messages[code] ?? messages[code.split("-")[0]] ?? en;
}

/** All message keys; adding a key here forces every locale above to provide it. */
export type Label = keyof Messages;

/** Selects user-facing text for the current host locale. */
export function text(label: Label): string {
  return lang(getLang())[label];
}