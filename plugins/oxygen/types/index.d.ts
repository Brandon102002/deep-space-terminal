export type Reading = {
  /** Context used, 0-100; null until the first response of the live window. */
  percent: number | null
  tokens: number | null
  window: number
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
    }
  }
}
