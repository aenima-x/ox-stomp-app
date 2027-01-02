// Which version is newer, and what GitHub says is the latest. The same as the end of Updates.swift.

/** What the page shows about updates. */
export interface UpdateState { current: string, automatic: boolean, available?: string }
export const updateActions = ['ask', 'open', 'dismiss', 'on', 'off'] as const
export type UpdateAction = typeof updateActions[number]

/** Three numbers, with or without the tag's "v". Anything else isn't a version. */
const numbers = (text: string) => /^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$/.exec(text)?.slice(1).map(Number)

export function isNewer(a: string, than: string): boolean {
  const x = numbers(a), y = numbers(than)
  if (!x || !y) return false
  const i = x.findIndex((n, k) => n !== y[k])
  return i >= 0 && x[i]! > y[i]!
}

/** From GitHub's answer about the latest release, without the "v". */
export function versionIn(text: string): string | undefined {
  let tag: unknown
  try { tag = (JSON.parse(text) as { tag_name?: unknown } | null)?.tag_name } catch { return undefined }
  return typeof tag === 'string' ? numbers(tag)?.join('.') : undefined
}
