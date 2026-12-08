# Verification: Korean (ko) translation

Adds `hidden/ko.lproj` (all 294 `Localizable.strings` keys and the 11 app menu strings in `Main.strings`) and registers `ko` in the Xcode project the same way pt-BR was registered in #594. The check below compares ko with en the way `LocaleCoverageTests` does: the same keys, and the same format specifiers and `\n` count for every key.

## Green run

Command: plutil -lint hidden/ko.lproj/*.strings
Exit: 0
Output:
hidden/ko.lproj/Localizable.strings: OK
hidden/ko.lproj/Main.strings: OK
Verdict: PASS

Command: python3 -c 'import json,re,subprocess as s;L=lambda l:json.loads(s.run(["plutil","-convert","json","-o","-","hidden/"+l+".lproj/Localizable.strings"],capture_output=True,check=True).stdout);t=re.compile(r"%(?:\d+\$)?(?:l|ll)?[@dDiufsScC%]|
");c=lambda v:sorted(t.findall(v));en,ko=L("en"),L("ko");bad=sorted(set(en)^set(ko))+[k for k in en if k in ko and c(en[k])!=c(ko[k])];print("en keys",len(en),"ko keys",len(ko),"mismatches",len(bad));[print("  mismatch:",repr(k)[:60]) for k in bad[:5]];raise SystemExit(1 if bad else 0)'
Exit: 0
Output:
en keys 294 ko keys 294 mismatches 0
Verdict: PASS

## Negative control

Each break is one edit to `hidden/ko.lproj/Localizable.strings`, run through `scripts/negctl.sh` (green, break, red, restore, green; it exited 0 each time).

Command: bash scripts/negctl.sh "<the python3 command above>" "sed -i.bak 's/\"%@에서도 사용 중\"/\"에서도 사용 중\"/' hidden/ko.lproj/Localizable.strings"
Exit: 0
Output:
en keys 294 ko keys 294 mismatches 1
  mismatch: 'Also used by %@'
Verdict: RED, as expected

Command: bash scripts/negctl.sh "<the python3 command above>" "sed -i.bak '/^\"Ignore drags\" = /d' hidden/ko.lproj/Localizable.strings"
Exit: 0
Output:
en keys 294 ko keys 293 mismatches 1
  mismatch: 'Ignore drags'
Verdict: RED, as expected

Restored after each break; the green run above is the run after the restore.

## Not proven

- No Xcode build or `scripts/test.sh` run: the Mac this was made on has no Xcode. CI runs both schemes.
- The screenshots in the PR come from Hidden Bar 1.13.4 (Homebrew, direct build) on macOS 27.2.1 with this branch's `ko.lproj` copied into the app bundle, not from a build of this branch. The strings are the same file.
