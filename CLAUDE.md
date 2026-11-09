
## Verification policy (this machine has 16 GB RAM)
- Default: run only the test targets for the code you changed, with
  -only-testing:<Target>, on ONE simulator (iPhone 18 Pro). Shut it down after.
- Build Release, the iOS 26 floor and the full suite ONLY when the prompt
  explicitly says "full gate".
- Never copy the repo or build a second copy for measurements unless the
  prompt explicitly asks for profiling.
- Never run builds in parallel; never boot more than one simulator.
- Use -jobs 4 on xcodebuild to cap CPU use.
- Always pass -parallel-testing-enabled NO to xcodebuild test.
