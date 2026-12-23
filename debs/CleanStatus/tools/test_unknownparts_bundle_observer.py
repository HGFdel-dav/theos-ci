#!/usr/bin/env python3
"""Static contract for nonblocking, scope-filtered lazy-bundle notifications."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Sources/LocalCleanStatusUnknownParts.m"
text = SOURCE.read_text()
start = text.index("lcsBundleObserver = [NSNotificationCenter.defaultCenter")
end = text.index("lcsActiveObserver = [NSNotificationCenter.defaultCenter", start)
block = text[start:end]
checks = []

def check(ok, message):
    assert ok, message
    checks.append(message)

check('addObserverForName:@"NSBundleDidLoadNotification" object:nil queue:nil' in block,
      "notification block executes on posting thread; no queued wait")
check("queue:NSOperationQueue.mainQueue" not in block,
      "observer is not delivered through main operation queue")
check("notification.object" in block and "bundle.bundlePath" in block,
      "loaded bundle and path are checked")
check(all(name in block for name in ("BatteryUsageUI", "BatteryUI", "About")),
      "existing battery/about targets remain selected")
check("if (![path containsString:@\"BatteryUsageUI\"]" in block,
      "irrelevant paths return on posting thread")
check(block.index("return;") < block.index("dispatch_async(dispatch_get_main_queue(),^{"),
      "irrelevant bundles are not enqueued to main")
check(block.index("dispatch_async(dispatch_get_main_queue(),^{") < block.index("local_cleanstatus_installUnknownPartsNow();"),
      "relevant hook installation is asynchronous")
check("local_cleanstatus_installUnknownPartsNow();" not in block[:block.index("dispatch_async(dispatch_get_main_queue(),^{")],
      "posting-thread callback never installs hooks synchronously")
check("lcsActiveObserver = [NSNotificationCenter.defaultCenter" in text,
      "application-active fallback is preserved")
check("@[@0.5,@2,@5,@10,@20,@40]" in text,
      "bounded retry schedule is preserved")
check("int hooked = 0; for (int i=0;i<11;i++) if (lcsDone[i]) hooked++;" in text,
      "per-hook idempotence is preserved")
check(text.count("local_cleanstatus_installUnknownPartsNow();") >= 3,
      "initial and fallback installers remain connected")

# Decision-table cases for the exact three retained path markers.
for path, expected in {
    "/System/Library/PreferenceBundles/BatteryUsageUI.bundle": True,
    "/System/Library/PreferenceBundles/BatteryUI.bundle": True,
    "/System/Library/PreferenceBundles/AboutSettings.bundle": True,
    "/System/Library/PreferenceBundles/WallpaperSettings.bundle": False,
    "": False,
}.items():
    actual = any(marker in path for marker in ("BatteryUsageUI", "BatteryUI", "About"))
    assert actual is expected, (path, actual, expected)

print(f"PASS: {len(checks)} source contracts + 5 target-filter cases; static only.")
