import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Limit, Reading } from '../types'

// ── State ────────────────────────────────────────────────────────────────
// $.state atoms survive a hot reload; module variables do not.
const reading = atom({ plugin: 'oxygen', key: 'reading' } as const, null, { shape: 'reading-1' })
const warned = atom({ plugin: 'oxygen', key: 'warned' } as const, 0)
const showPet = atom({ plugin: 'oxygen', key: 'showPet' } as const, true)
const scene = atom({ plugin: 'oxygen', key: 'scene' } as const, null)
const limit5h = atom({ plugin: 'oxygen', key: 'limit5h' } as const, null, { shape: 'limit-1' })
const warned5h = atom({ plugin: 'oxygen', key: 'warned5h' } as const, 0)

const PET_STORE_KEY = 'showPet' // $.store persists across sessions

// ── Palette (raw truecolor; Windows Terminal draws these as-is) ─────────
const C = {
  star: '#8b9bd6', // dim periwinkle for decoration
  label: '#b9a7ff', // nebula violet
  ok: '#5ee6d0', // aurora teal
  low: '#ffc861', // solar amber
  crit: '#ff5d7a', // red giant
  empty: '#3b3f66', // deep-space slate
}

// ── Gauge drawing ────────────────────────────────────────────────────────
const PARTIAL = ['', '▏', '▎', '▍', '▌', '▋', '▊', '▉']

/** A bar of `width` cells filled to `fraction` (0-1), smooth to 1/8 cell. */
function bar(fraction: number, width: number): { filled: string; empty: string } {
  const eighths = Math.round(Math.max(0, Math.min(1, fraction)) * width * 8)
  const full = Math.floor(eighths / 8)
  const part = PARTIAL[eighths % 8]
  const used = full + (part ? 1 : 0)
  return { filled: '█'.repeat(full) + part, empty: '·'.repeat(Math.max(0, width - used)) }
}

/** Bar color by context USED: teal, then amber from 60%, red from 80%. */
function colorFor(used: number): string {
  if (used >= 80) return C.crit
  if (used >= 60) return C.low
  return C.ok
}

/** 116000 -> "116k", 1000000 -> "1M", 1250000 -> "1.3M". */
function kilo(n: number): string {
  if (n >= 1_000_000) return `${Number((n / 1_000_000).toFixed(1))}M`
  return n >= 1000 ? `${Math.round(n / 1000)}k` : String(n)
}

/** The astronaut's face and mood for a context-used percentage. */
function pet(used: number | null): { face: string; mood: string } {
  if (used === null) return { face: '[-.-]ᶻᶻ', mood: 'docked' }
  if (used < 40) return { face: '[•ᴗ•]✧', mood: 'cruising' }
  if (used < 65) return { face: '[•_•]', mood: 'steady orbit' }
  if (used < 75) return { face: '[-_-]', mood: 'air getting thin' }
  if (used < 90) return { face: '[°□°]', mood: 'low oxygen!' }
  return { face: '[×_×]', mood: 'MAYDAY — /compact' }
}

/**
 * The background's name, written by the deep-space-terminal rotator to
 * %LOCALAPPDATA%\DeepSpaceTerminal\current.json. Absent where the rotator isn't
 * installed (or on macOS/Linux): then the gauge simply shows no name.
 */
async function readScene($: EngineInterface): Promise<string | null> {
  try {
    const home = await $.env.get('LOCALAPPDATA')
    if (!home) return null
    const raw = await $.fs.read(`${home}/DeepSpaceTerminal/current.json`)
    const title = JSON.parse(raw)?.title
    return typeof title === 'string' && title ? title : null
  } catch {
    return null
  }
}

type RateLimit = { kind: string; percentUsed: number; resetsAt?: string }

/** The five_hour window out of a rate-limit list, or null. */
function pickFiveHour(limits: readonly RateLimit[]): Limit | null {
  const w = limits.find(l => l.kind === 'five_hour')
  return w ? { percent: Math.round(w.percentUsed), resetsAt: w.resetsAt ?? null } : null
}

/** "resets 9:40 PM (2h 13m)", or "resetting…" once the time has passed. */
function resetLabel(iso: string | null, now: number): string {
  if (!iso) return ''
  const at = new Date(iso)
  const ms = at.getTime() - now
  if (Number.isNaN(ms)) return ''
  if (ms <= 0) return 'resetting…'
  const mins = Math.ceil(ms / 60000)
  const left = mins >= 60 ? `${Math.floor(mins / 60)}h ${mins % 60}m` : `${mins}m`
  const clock = at.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
  return `resets ${clock} (${left})`
}

/** Store the 5-hour window and toast at 80% / 95%; re-arm after a reset. */
async function record5h($: EngineInterface, next5h: Limit | null): Promise<void> {
  await update($, limit5h, () => next5h)
  if (!next5h) return
  const used = next5h.percent
  const level = await read($, warned5h)
  if (used >= 95 && level < 95) {
    $.ui.toast(`✦ 5-hour window ${used}% used. ${resetLabel(next5h.resetsAt, Date.now())}`)
    await update($, warned5h, () => 95)
  } else if (used >= 80 && level < 80) {
    $.ui.toast(`✦ 5-hour window ${used}% used. ${resetLabel(next5h.resetsAt, Date.now())}`)
    await update($, warned5h, () => 80)
  } else if (used < 50 && level > 0) {
    await update($, warned5h, () => 0)
  }
}

async function refresh5h($: EngineInterface): Promise<void> {
  try {
    const { rateLimits } = await $.session.usage()
    await record5h($, pickFiveHour(rateLimits))
  } catch {
    // usage unavailable: keep the last reading
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const stored = await $.store.get(PET_STORE_KEY)
    await update($, showPet, () => (typeof stored === 'boolean' ? stored : true))
    const name = await readScene($)
    await update($, scene, () => name)
    await refresh5h($)
    await $.command.register({
      name: 'o2',
      description: 'Oxygen (context) readout; "/o2 pet" toggles the astronaut',
    })
    return next(e)
  })

  // Fires whenever usage changes: context feeds CTX, rateLimits feeds 5H.
  on('session.measure', async ($, e, next) => {
    if (e.changed.includes('rateLimits')) await record5h($, pickFiveHour(e.rateLimits))

    if (e.changed.includes('context')) {
      const used = e.context.percent ?? null
      const r: Reading = { percent: used, tokens: e.context.tokens ?? null, window: e.context.window }
      await update($, reading, () => r)

      if (used !== null) {
        const level = await read($, warned)
        if (used >= 90 && level < 90) {
          $.ui.toast(`✦ MAYDAY: context ${used}% full — consider /compact.`)
          await update($, warned, () => 90)
        } else if (used >= 75 && level < 75) {
          $.ui.toast(`✦ Low oxygen: context ${used}% full. Wrap up or /compact soon.`)
          await update($, warned, () => 75)
        } else if (used < 70 && level > 0) {
          // Compaction (or a fresh window) refilled the tank: re-arm the alarms.
          await update($, warned, () => 0)
        }
      }
    }
    return next(e)
  })

  // The rotator switches images twice a week: re-check after each turn (cheap).
  on('turn.complete', async ($, e, next) => {
    const name = await readScene($)
    if (name !== (await read($, scene))) await update($, scene, () => name)
    await refresh5h($) // keeps the reset countdown current
    return next(e)
  })

  on('command.run', { command: 'o2' }, async ($, e) => {
    const arg = e.args.trim().toLowerCase()
    if (arg.startsWith('pet')) {
      const want = arg.endsWith('on') ? true : arg.endsWith('off') ? false : !(await read($, showPet))
      await update($, showPet, () => want)
      await $.store.set(PET_STORE_KEY, want)
      return { text: `Astronaut companion ${want ? 'on' : 'off'}.` }
    }
    const r = await read($, reading)
    const l = await read($, limit5h)
    const fiveH = l ? `\n5-hour window: ${l.percent}% used${l.resetsAt ? `, ${resetLabel(l.resetsAt, Date.now())}` : ''}.` : ''
    if (!r || r.percent === null) return { text: `O₂ gauge: no reading yet (waiting for the first response).${fiveH}` }
    return {
      text: `Context ${r.percent}% full (${kilo(r.tokens ?? 0)} of ${kilo(r.window)} tokens).${fiveH}`,
    }
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey) return next(e)

    const { Box, Text } = $.ui.resolve(e)
    const r = await read($, reading)
    const withPet = await read($, showPet)
    const sceneName = await read($, scene)
    const used = r?.percent ?? null
    const columns = e.viewport?.columns ?? 100

    // Leave room for the label, numbers and pet; keep the bar 10-40 cells.
    // The background name goes last and is the first thing dropped when narrow.
    const sceneCols = sceneName ? sceneName.length + 6 : 0
    const showScene = sceneName !== null && columns - (withPet ? 62 : 38) - sceneCols >= 10
    const width = Math.max(10, Math.min(40, columns - (withPet ? 62 : 38) - (showScene ? sceneCols : 0)))
    // One number, one meaning: the bar FILLS as the context window fills.
    const color = used === null ? C.empty : colorFor(used)
    const { filled, empty } = bar((used ?? 0) / 100, width)
    const p = pet(used)

    // Second row: the 5-hour window, same bar width so the two gauges line up.
    const l = await read($, limit5h)
    const l5 = l ? bar(l.percent / 100, width) : null
    const l5color = l ? colorFor(l.percent) : C.empty
    const l5reset = l ? resetLabel(l.resetsAt, Date.now()) : ''

    return (
      <Box flexDirection="column" marginTop={1}>
      <Box>
        <Text color={C.star}>✦ </Text>
        <Text color={C.label} bold>CTX </Text>
        <Text color={C.empty}>▕</Text>
        <Text color={color}>{filled}</Text>
        <Text color={C.empty}>{empty}</Text>
        <Text color={C.empty}>▏</Text>
        <Text color={color} bold>
          {' '}
          {used === null ? '--' : `${used}%`}
        </Text>
        <Text color={C.star} dimColor>
          {used === null || r === null
            ? '  awaiting telemetry'
            : `  ${kilo(r.tokens ?? 0)} / ${kilo(r.window)}`}
        </Text>
        {withPet && (
          <Text color={used !== null && used >= 75 ? color : C.label}>
            {'   '}
            {p.face} <Text dimColor>{p.mood}</Text>
          </Text>
        )}
        {showScene && (
          <Text color={C.star} dimColor>
            {'   🔭 '}
            {sceneName}
          </Text>
        )}
      </Box>
      {l && l5 && (
        <Box>
          <Text color={C.star}>✦ </Text>
          <Text color={C.label} bold>5H  </Text>
          <Text color={C.empty}>▕</Text>
          <Text color={l5color}>{l5.filled}</Text>
          <Text color={C.empty}>{l5.empty}</Text>
          <Text color={C.empty}>▏</Text>
          <Text color={l5color} bold>
            {' '}
            {`${l.percent}%`}
          </Text>
          {l5reset !== '' && (
            <Text color={C.star} dimColor>
              {'  '}
              {l5reset}
            </Text>
          )}
        </Box>
      )}
      </Box>
    )
  })
}
