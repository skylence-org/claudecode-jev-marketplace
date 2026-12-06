import { test, expect, mock } from 'claude-code/testing'

import { addSample, burnRate, compactWindow, handoff, paceBar, resetLabel, MINUTE, HOUR } from '../hooks/meters'

test('burn rate: percent per hour over the last ten minutes', async () => {
  const now = 100 * MINUTE
  let h = addSample([], { at: now - 10 * MINUTE, five: 20 })
  h = addSample(h, { at: now - 5 * MINUTE, five: 22 })
  h = addSample(h, { at: now, five: 25 })
  // 5 points in 10 minutes = 30 %/h
  expect(burnRate(h, 'five', now)).toBe(30)
  // one sample: no rate; samples 10 s apart: only the first is kept
  expect(burnRate([{ at: now, five: 25 }], 'five', now)).toBeUndefined()
  expect(addSample(h, { at: now + 10_000, five: 26 })).toBe(h)
})

test('pace bar: used, the gap to the time elapsed, the rest', async () => {
  const now = Date.UTC(2026, 9, 9, 12, 0)
  // 5h window with 2h34 left: 49% of it elapsed, 3 of 6 cells
  const resets = new Date(now + 154 * MINUTE).toISOString()
  const behind = paceBar(21, 'five_hour', resets, now)
  expect(behind.used + behind.gap + behind.rest).toBe('━╍╍───')
  expect(behind.color).toBe('greenBright')
  expect(behind.ahead).toBe(false)
  // 75% used at 49% elapsed: ahead by more than 15 points, the gap in red
  const ahead = paceBar(75, 'five_hour', resets, now)
  expect(ahead.used + ahead.gap + ahead.rest).toBe('━━━╍╍─')
  expect(ahead.color).toBe('red')
  expect(ahead.ahead).toBe(true)
  // a little ahead: yellow
  expect(paceBar(55, 'five_hour', resets, now).color).toBe('yellow')
  // past 90% is red whatever the clock says
  expect(paceBar(92, 'seven_day', new Date(now + HOUR).toISOString(), now).color).toBe('red')
})

test('reset label and handoff banner, as the old HUD wrote them', async () => {
  const now = new Date(2026, 9, 9, 12, 0).getTime()
  expect(resetLabel(new Date(2026, 9, 9, 14, 20).toISOString(), now)).toBe('resets 14:20')
  expect(resetLabel(new Date(2026, 9, 16, 9, 0).toISOString(), now)).toBe('resets fri 09:00')
  expect(resetLabel(undefined, now)).toBe('')
  expect(handoff(40, 50)).toBeUndefined()
  expect(handoff(55, 35)?.text).toBe('handoff')
  expect(handoff(62, 0)?.text).toBe('handoff')
  expect(handoff(86, 0)?.text).toBe('handoff now')
})

const USAGE = {
  startedAt: 0,
  context: { tokens: 188_000, window: 1_000_000, percent: 19 },
  rateLimits: [
    { kind: 'five_hour', percentUsed: 21, resetsAt: new Date(154 * MINUTE).toISOString() },
    { kind: 'seven_day', percentUsed: 58, resetsAt: new Date(3 * 24 * HOUR).toISOString() },
  ],
}

function world(on: any) {
  const clock = mock.clock(on, { now: 0 })
  mock.store(on, {})
  on('session.start', (_$: any, e: any) => ({ cwd: e.cwd ?? '/tmp' }))
  on('session.model', () => ({ value: 'claude-opus-5-5' }))
  on('settings.read', () => ({ value: {} }))
  on('session.usage', () => ({ value: USAGE }))
  on('session.measure', (_$: any, e: any) => ({ changed: e.changed }))
  on('ui.invalidate', () => ({ value: undefined }))
  on('ui.render', ($: any, e: any) => $.ui.resolve(e).Box({ children: [] }))
  return clock as any
}

async function lines($: any) {
  const ui = await $.ui.mount({ plugin: 'claudecodemonitor-hud-mod', surface: 'terminal', component: 'AbovePrompt', props: { bodyColumns: 200 } as any })
  return ((await ui.findAll({ type: 'Text' })) as any[]).map(t => t.text).join('')
}

test('the meters line: context and limits against the clock', async ($, on) => {
  world(on)
  await $.session.start({ source: 'startup', cwd: '/tmp' } as any)
  const text = await lines($)
  expect(text).toContain('ctx ━━━─── 47% of 400k · 212k safe')
  expect(text).not.toContain('handoff')
  expect(text).toContain(` │ 5h ▸ ━╍╍─── 21% · ${resetLabel(USAGE.rateLimits[0]!.resetsAt, 0)}`)
  expect(text).toContain(`   7d ▸ ━━━─── 58% · ${resetLabel(USAGE.rateLimits[1]!.resetsAt, 0)}`)
  expect(text).not.toContain('$')
})

test('the meters line draws in the Desktop app too', async ($, on) => {
  world(on)
  await $.session.start({ source: 'startup', cwd: '/tmp' } as any)
  const ui = await $.ui.mount({ plugin: 'claudecodemonitor-hud-mod', surface: 'desktop', component: 'AbovePrompt', props: { bodyColumns: 120 } as any })
  const text = ((await ui.findAll({ type: 'Text' })) as any[]).map(t => t.text).join('')
  expect(text).toContain('47% of 400k · 212k safe')
  expect(text).toContain('5h ▸ ')
})

test('a fast burn drives the handoff banner, never a rate or run-out segment', async ($, on) => {
  const clock = world(on)
  await $.session.start({ source: 'startup', cwd: '/tmp' } as any)
  // 21% -> 61% in 10 minutes: 240 %/h, which once drew a rate and a run-out warning
  await clock.advance(10 * MINUTE)
  await $.session.measure({
    context: { tokens: 900_000, window: 1_000_000, percent: 90 },
    rateLimits: [{ kind: 'five_hour', percentUsed: 61, resetsAt: USAGE.rateLimits[0]!.resetsAt }],
    changed: ['context', 'rateLimits'],
  } as any)
  const text = await lines($)
  expect(text).toContain('handoff now')
  expect(text).toContain(`5h ▸ ━━━╍── 61% · ${resetLabel(USAGE.rateLimits[0]!.resetsAt, 10 * MINUTE)}`)
  expect(text).not.toContain('%/h')
  expect(text).not.toContain('limit ~')
  expect(text).not.toContain('7d')
})

test('compact window: auto-compact fires near 400k on a 1M model, not at the full window', async () => {
  // Claude Code 2.1.334: unset or "auto" compacts near 400k on 1M models
  expect(compactWindow(1_000_000, undefined)).toBe(400_000)
  expect(compactWindow(1_000_000, 'auto')).toBe(400_000)
  // an explicit window wins, as a number or the /autocompact spelling
  expect(compactWindow(1_000_000, 1_000_000)).toBe(1_000_000)
  expect(compactWindow(1_000_000, '1M')).toBe(1_000_000)
  expect(compactWindow(1_000_000, '600k')).toBe(600_000)
  expect(compactWindow(1_000_000, '250000')).toBe(250_000)
  // never past the model's window; a 200k model is left alone
  expect(compactWindow(200_000, undefined)).toBe(200_000)
  expect(compactWindow(200_000, '1M')).toBe(200_000)
  // garbage reads as auto
  expect(compactWindow(1_000_000, 'soon')).toBe(400_000)
})
