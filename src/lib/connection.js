// When the workspace server cannot be reached, every browser words it
// differently and none of them say anything a tester can act on: Chrome gives
// "Failed to fetch", Firefox "NetworkError…", Safari "Load failed". This is the
// one place that recognises that family of errors and says what it means.

const NETWORK_SIGNS = [
  'failed to fetch',            // Chrome, Edge
  'networkerror',               // Firefox
  'load failed',                // Safari
  'fetch failed',               // undici / node
  'network request failed',
  'err_name_not_resolved',      // the host does not resolve — a paused project
  'err_internet_disconnected',
  'err_connection',
  'err_network',
]

export function isNetworkError(error) {
  const message = typeof error === 'string' ? error : error?.message
  if (!message) return false
  const lower = message.toLowerCase()
  return NETWORK_SIGNS.some((sign) => lower.includes(sign))
}

// Says which end of the wire is at fault, as far as the browser can tell. A
// Supabase project on the free plan sleeps after a week without traffic, and
// then its address stops resolving — which looks exactly like this.
export function networkErrorMessage() {
  const offline = typeof navigator !== 'undefined' && navigator.onLine === false
  return offline
    ? 'You appear to be offline. Check your connection and try again.'
    : 'Can’t reach the workspace server. It may be paused or still starting up — try again in a minute, and ask an admin to check the project if it keeps failing.'
}

// Pass anything an error handler received; get back something worth showing.
export const describeError = (error) =>
  isNetworkError(error) ? networkErrorMessage() : (typeof error === 'string' ? error : error?.message)
