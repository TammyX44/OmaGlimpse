// Off-screen spawn budget harness for SamplingPolicy. No Quickshell required.
const model = require('../lib/SamplingModel.js')

const durationMs = Number(process.env.SAMPLING_HARNESS_MS || 60000)
const mode = process.env.SAMPLING_HARNESS_MODE || 'events'
const legacy = model.simulateLegacySpawns(durationMs, model.POLL_LEGACY_MS)
const planner = model.createSpawnPlanner({ monitoringEnabled: true, mode: mode === 'legacy' ? 'legacy' : 'events' })
planner.onBoot()
for (let t = 0; t <= durationMs; t += 250) planner.tick(t)
const current = planner.spawnTotals()

console.log('SAMPLING_SPAWN_HARNESS')
console.log('duration_ms', durationMs)
console.log('legacy_exec_estimate', legacy)
console.log('mode', mode)
console.log('lock_poll', current.lockPoll)
console.log('display_poll', current.displayPoll)
console.log('lock_dbus_starts', current.lockDBus)
console.log('total', current.total)
