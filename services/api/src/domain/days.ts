import { addDays } from './dates.js';
import type { Block } from './rotation.js';

export interface DayTargets {
  stretch_seconds: number;
  meditate_seconds: number;
  move_reps: number;
}

export interface DayRepEvent {
  local_date: string;
  block: Block;
  reps: number;
  deleted_at?: string | Date | null;
}

export interface DayStretchEvent {
  local_date: string;
  active_seconds: number;
  deleted_at?: string | Date | null;
}

export interface DayMeditationEvent {
  local_date: string;
  seconds: number;
  deleted_at?: string | Date | null;
}

export interface DayStatus {
  local_date: string;
  stretch: {
    done: boolean;
    best_seconds: number;
    total_seconds: number;
    target_seconds: number;
  };
  meditate: {
    done: boolean;
    best_seconds: number;
    total_seconds: number;
    target_seconds: number;
  };
  move: {
    done: boolean;
    target_reps: number;
    legs: number;
    core: number;
    upper: number;
    total_reps: number;
  };
  complete: boolean;
  musts_done: number;
}

export interface DayCompletionFlags {
  stretch: boolean;
  meditate: boolean;
  move: boolean;
  complete: boolean;
}

export interface StreakPair {
  current: number;
  best: number;
}

export interface AllStreaks {
  overall: StreakPair;
  stretch: StreakPair;
  meditate: StreakPair;
  move: StreakPair;
}

/**
 * Evaluates completion and totals for a single local_date from non-deleted events and targets.
 */
export function evaluateDay(params: {
  localDate: string;
  targets: DayTargets;
  repEntries: readonly DayRepEvent[];
  stretchSessions: readonly DayStretchEvent[];
  meditationSessions: readonly DayMeditationEvent[];
}): DayStatus {
  const { localDate, targets } = params;

  let bestStretch = 0;
  let totalStretch = 0;
  for (const s of params.stretchSessions) {
    if (s.deleted_at != null || s.local_date !== localDate) continue;
    totalStretch += s.active_seconds;
    if (s.active_seconds > bestStretch) bestStretch = s.active_seconds;
  }

  let bestMeditate = 0;
  let totalMeditate = 0;
  for (const m of params.meditationSessions) {
    if (m.deleted_at != null || m.local_date !== localDate) continue;
    totalMeditate += m.seconds;
    if (m.seconds > bestMeditate) bestMeditate = m.seconds;
  }

  let legs = 0;
  let core = 0;
  let upper = 0;
  for (const r of params.repEntries) {
    if (r.deleted_at != null || r.local_date !== localDate) continue;
    if (r.block === 'legs') legs += r.reps;
    else if (r.block === 'core') core += r.reps;
    else if (r.block === 'upper') upper += r.reps;
  }

  const stretchDone = bestStretch >= targets.stretch_seconds;
  const meditateDone = bestMeditate >= targets.meditate_seconds;
  const moveDone =
    legs >= targets.move_reps &&
    core >= targets.move_reps &&
    upper >= targets.move_reps;
  const complete = stretchDone && meditateDone && moveDone;
  const mustsDone = (stretchDone ? 1 : 0) + (meditateDone ? 1 : 0) + (moveDone ? 1 : 0);

  return {
    local_date: localDate,
    stretch: {
      done: stretchDone,
      best_seconds: bestStretch,
      total_seconds: totalStretch,
      target_seconds: targets.stretch_seconds,
    },
    meditate: {
      done: meditateDone,
      best_seconds: bestMeditate,
      total_seconds: totalMeditate,
      target_seconds: targets.meditate_seconds,
    },
    move: {
      done: moveDone,
      target_reps: targets.move_reps,
      legs,
      core,
      upper,
      total_reps: legs + core + upper,
    },
    complete,
    musts_done: mustsDone,
  };
}

function computeSingleStreak(
  dayMap: ReadonlyMap<string, DayCompletionFlags>,
  sortedDatesUpToToday: readonly string[],
  today: string,
  selector: (flags: DayCompletionFlags) => boolean
): StreakPair {
  // Current streak: include today if done; if today is in progress (not done), start at yesterday.
  let cursor = dayMap.get(today) && selector(dayMap.get(today)!) ? today : addDays(today, -1);
  let current = 0;
  while (true) {
    const flags = dayMap.get(cursor);
    if (!flags || !selector(flags)) {
      break;
    }
    current += 1;
    cursor = addDays(cursor, -1);
  }

  // Best streak: walk sorted calendar dates <= today.
  let best = 0;
  let run = 0;
  let prevTrueDate: string | null = null;

  for (const date of sortedDatesUpToToday) {
    const flags = dayMap.get(date);
    if (!flags || !selector(flags)) {
      continue;
    }
    if (prevTrueDate !== null && addDays(prevTrueDate, 1) === date) {
      run += 1;
    } else {
      run = 1;
    }
    if (run > best) {
      best = run;
    }
    prevTrueDate = date;
  }

  return { current, best };
}

/**
 * Computes current and best streaks (overall and per-must) using pure calendar-date arithmetic.
 */
export function computeStreaks(
  dayMap: ReadonlyMap<string, DayCompletionFlags>,
  today: string
): AllStreaks {
  const sortedDatesUpToToday = Array.from(dayMap.keys())
    .filter((d) => d <= today)
    .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));

  return {
    overall: computeSingleStreak(dayMap, sortedDatesUpToToday, today, (f) => f.complete),
    stretch: computeSingleStreak(dayMap, sortedDatesUpToToday, today, (f) => f.stretch),
    meditate: computeSingleStreak(dayMap, sortedDatesUpToToday, today, (f) => f.meditate),
    move: computeSingleStreak(dayMap, sortedDatesUpToToday, today, (f) => f.move),
  };
}
