// login1 lives on the SYSTEM bus. A wrong bus flag makes gdbus exit at once
// ("Multiple connection endpoints specified" / ServiceUnknown), which silently
// turns the event-driven lock detection back into polling.
const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const source = fs.readFileSync(path.join(__dirname, "..", "components", "SamplingPolicy.qml"), "utf8")
const commands = source.split("\n").filter(line => /command:\s*\["gdbus"/.test(line) || /^\s*"--(dest|object-path|method)"/.test(line))

test("every gdbus call to login1 uses the system bus only", () => {
  const lines = source.split("\n").filter(line => line.includes('"gdbus"'))
  assert.ok(lines.length >= 2, "expected the monitor and the LockedHint call")
  for (const line of lines) {
    assert.ok(line.includes('"--system"'), "missing --system: " + line.trim())
    assert.ok(!line.includes('"--session"'), "login1 is not on the session bus: " + line.trim())
    assert.ok(!line.includes('"-y"') || !line.includes('"--system"'), "conflicting bus flags: " + line.trim())
  }
  assert.ok(commands.length > 0)
})

// Ids are not properties of the root object: `root.lockDBusProc` is undefined
// and throws a TypeError at runtime that the offscreen tests (which run with
// monitoring off) never hit.
test("child objects are referenced by id, never through root", () => {
  const ids = [...source.matchAll(/^\s*id:\s*([A-Za-z0-9_]+)\s*$/gm)].map(m => m[1]).filter(id => id !== "root")
  assert.ok(ids.length >= 4)
  for (const id of ids) {
    assert.ok(!new RegExp("\\broot\\." + id + "\\b").test(source), "root." + id + " is undefined; use " + id)
  }
})
