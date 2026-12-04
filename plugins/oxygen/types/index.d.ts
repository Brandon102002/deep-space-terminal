export type Reading = {
  /** Context used, 0-100; null until the first response of the live window. */
  percent: number | null
  tokens: number | null
  window: number
}

/** The 5-hour rate-limit window. */
export type Limit = {
  /** Used, 0-100. */
  percent: number
  /** When the window resets, ISO 8601; null when not reported. */
  resetsAt: string | null
}

declare module 'claude-code' {
  interface PluginState {
    oxygen: {
      reading: Shaped<Reading | null>
      /** Highest warning level already toasted: 0, 75 or 90. */
      warned: number
      showPet: boolean
      /** Name of the terminal background now showing (from the JWST rotator). */
      scene: string | null
      /** The 5-hour usage window; null off a subscription or before a reading. */
      limit5h: Shaped<Limit | null>
      /** Highest 5-hour warning already toasted: 0, 80 or 95. */
      warned5h: number
    }
  }
}
