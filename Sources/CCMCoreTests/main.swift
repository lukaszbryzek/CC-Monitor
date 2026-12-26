// Test runner entry point. Each task adds a `func <name>Checks()` in its own
// Checks_*.swift file and wires a call in here. `t.finish()` must be last.

dateParseChecks()
formatChecks()
usageZoneChecks()
usageParserChecks()
snapshotCacheChecks()
await keychainReaderChecks()
reducerChecks()
await usageClientChecks()
await usageStoreChecks()

t.finish()
