import CCMCore

func usageZoneChecks() {
    t.group("UsageZone")
    for (percent, zone) in [(0.0, UsageZone.green), (49.9, .green), (50, .amber), (69.9, .amber),
                            (70, .red), (89.9, .red), (90, .critical), (120, .critical)] {
        t.equal(UsageZone(percent: percent), zone)
    }
}
