# Refuses pop-up menus in Settings and the Setup Guide: on recent macOS they
# can show only the chosen item, so choices look missing. Run by build.sh.
import sys
bad = []
for f in ["Sources/SettingsView.swift", "Sources/Onboarding.swift"]:
    lines = open(f).read().split("\n")
    for i, l in enumerate(lines):
        if "pickerStyle(.menu)" in l or "Menu {" in l:
            bad.append(f"{f}:{i+1} pop-up menu")
        if "Picker(" in l and not any("pickerStyle(" in x for x in lines[i:i + 12]):
            bad.append(f"{f}:{i+1} picker with no style (a pop-up menu in Settings)")
if bad:
    print("error: use ChoiceGrid or a segmented picker instead:\n  " + "\n  ".join(bad))
    sys.exit(1)
