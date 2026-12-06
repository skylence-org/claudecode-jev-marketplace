// The meters line: context, 5h and 7d limits against the clock. Pure
// functions over readings; register.ts feeds them.

export type Limit = { kind: string; percentUsed: number; resetsAt?: string }
export type Sample = { at: number; five?: number; seven?: number }
export type Reading = { tokens?: number; window: number; percent?: number; rateLimits: Limit[] }

export const MINUTE = 60_000
export const HOUR = 60 * MINUTE
// Burn rate over the last ten minutes of samples, behind the handoff banner;
// it reacts within a few renders where the whole-window average would hide a burst.
export const RATE_SPAN = 10 * MINUTE
// One sample per 20 s at most, kept twice as long as the rate looks back.
export const SAMPLE_GAP = 20_000
export const KEEP_MS = 2 * RATE_SPAN

export const CONTEXT_WARN = 60
export const CONTEXT_HANDOFF = 85

// Appends a sample unless the last one is too recent, and drops what is older
// than KEEP_MS. Returns the new history.
export function addSample(history: Sample[], sample: Sample): Sample[] {
  const last = history[history.length - 1]
  if (last && sample.at - last.at < SAMPLE_GAP) return history
  return [...history, sample].filter(s => sample.at - s.at <= KEEP_MS)
}

// Percent per hour over the last RATE_SPAN, from the oldest sample inside
// it to the newest; undefined with fewer than two samples or no movement.
export function burnRate(history: Sample[], key: 'five' | 'seven', now: number): number | undefined {
  const recent = history.filter(s => now - s.at <= RATE_SPAN && s[key] !== undefined)
  const first = recent[0]
  const last = recent[recent.length - 1]
  if (!first || !last || first === last || last.at === first.at) return undefined
  const delta = (last[key] as number) - (first[key] as number)
  if (delta <= 0) return 0
  return (delta * HOUR) / (last.at - first.at)
}

export const SPANS: Record<string, number> = { five_hour: 5 * HOUR, seven_day: 7 * 24 * HOUR }
export const PACE_CELLS = 6
export const PACE_ALERT = 15

export type PaceBar = { used: string; gap: string; rest: string; color: string; ahead: boolean }

// A limit against the clock, after token-weather-usage: `━` what is used,
// `╍` the gap between usage and the time elapsed in the window, `─` the rest.
// Behind the clock the gap is dim; ahead of it, it takes the bar's color.
// Green while usage keeps behind time, yellow ahead, red more than 15 points
// ahead or past 90%.
export function paceBar(percentUsed: number, kind: string, resetsAt: string | undefined, now: number, cells = PACE_CELLS): PaceBar {
  const span = SPANS[kind]
  const reset = resetsAt ? Date.parse(resetsAt) : NaN
  const elapsedPct = span && Number.isFinite(reset) ? Math.min(100, Math.max(0, (100 * (span - (reset - now))) / span)) : percentUsed
  const toCells = (p: number) => Math.min(cells, Math.max(0, Math.round((p / 100) * cells)))
  const used = toCells(percentUsed)
  const elapsed = toCells(elapsedPct)
  const ahead = percentUsed > elapsedPct
  const color = percentUsed >= 90 || percentUsed - elapsedPct > PACE_ALERT ? 'red' : ahead ? 'yellow' : 'greenBright'
  const low = Math.min(used, elapsed)
  const high = Math.max(used, elapsed)
  return { used: '━'.repeat(low), gap: '╍'.repeat(high - low), rest: '─'.repeat(cells - high), color, ahead }
}

// "resets 14:20" today, "resets Fri 09:00" on another day; "" when unknown.
export function resetLabel(iso: string | undefined, now: number): string {
  const at = iso ? Date.parse(iso) : NaN
  if (!Number.isFinite(at)) return ''
  const sameDay = new Date(at).toDateString() === new Date(now).toDateString()
  const day = new Date(at).toLocaleDateString('en-US', { weekday: 'short' }).toLowerCase()
  return `resets ${sameDay ? '' : `${day} `}${clock(at)}`
}

// The old HUD's handoff banner: soon from 60% (or 50% on a hot 5h burn), now from 85%.
export function handoff(percent: number, fiveHourRate: number | undefined): { text: string; color: string; bold?: boolean } | undefined {
  if (percent >= CONTEXT_HANDOFF) return { text: 'handoff now', color: 'red', bold: true }
  if (percent >= CONTEXT_WARN) return { text: 'handoff', color: 'yellow' }
  if (percent >= 50 && (fiveHourRate ?? 0) > 30) return { text: 'handoff', color: 'yellow' }
  return undefined
}

export const contextColor = (percent: number) => (percent >= CONTEXT_HANDOFF ? 'red' : percent >= CONTEXT_WARN ? 'yellow' : 'greenBright')

// Where auto-compact actually fires. Claude Code 2.1.334 moved `auto` (the
// unset default) to near 400k on 1M models; a saved autoCompactWindow (a
// number, or /autocompact's "1M" / "600k" spelling) wins, never past the
// model's own window. Measuring against the full 1M put compaction at ~37%,
// below every handoff threshold.
export const AUTO_COMPACT_1M = 400_000
export function compactWindow(window: number, setting: unknown): number {
  let n: number | undefined
  if (typeof setting === 'number' && setting > 0) n = setting
  else if (typeof setting === 'string') {
    const m = /^\s*(\d+(?:\.\d+)?)\s*([km]?)\s*$/i.exec(setting)
    if (m) n = Number(m[1]) * (m[2].toLowerCase() === 'm' ? 1_000_000 : m[2].toLowerCase() === 'k' ? 1000 : 1)
  }
  if (n !== undefined && n > 0) return Math.min(window, Math.round(n))
  return window >= 1_000_000 ? Math.min(window, AUTO_COMPACT_1M) : window
}

export const compact = (n: number) => (n >= 1_000_000 ? `${+(n / 1_000_000).toFixed(1)}m` : n >= 1000 ? `${Math.round(n / 1000)}k` : String(n))

export function clock(at: number): string {
  const d = new Date(at)
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
}
