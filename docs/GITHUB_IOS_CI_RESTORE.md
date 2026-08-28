# Restoring GitHub Actions iOS CI

**Why missing:** Branch was pushed without \`.github/workflows/ios-ci.yml\` because the HTTPS PAT lacked GitHub **\`workflow\`** scope.

**To restore:** PAT with \`workflow\` scope or SSH remote; add file below at \`.github/workflows/ios-ci.yml\`; commit and push.

```yaml
name: iOS CI

on:
  push:
    branches-ignore:
      - main
  pull_request:
    branches-ignore:
      - main

jobs:
  build-and-test:
    runs-on: macos-15
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Select Xcode
        run: sudo xcode-select -s /Applications/Xcode.app

      - name: Resolve iOS Simulator
        id: sim
        run: |
          NAME=$(xcrun simctl list devices available -j | python3 -c "
          import json, sys
          devices = json.load(sys.stdin)['devices']
          for runtime in sorted(devices.keys(), reverse=True):
              for dev in devices[runtime]:
                  if dev.get('isAvailable') and 'iPhone' in dev.get('name', ''):
                      print(dev['name'])
                      sys.exit(0)
          sys.exit(1)
          ")
          echo "name=$NAME" >> "$GITHUB_OUTPUT"
          echo "Using simulator: $NAME"

      - name: Secret scan
        run: ./scripts/check-secrets.sh

      - name: Auth validation (Node + build + tests)
        run: IOS_SIMULATOR="${{ steps.sim.outputs.name }}" ./scripts/validate-auth.sh
```
