"""Compare bootc status --json from stdin with the production ISO manifest."""

import json
import sys

# bootc can print a mount warning before the JSON on this installation.
# Keep that warning in the serial log and parse only the JSON document.
output = sys.stdin.read()
status = json.loads(output[output.index("{"):])
booted = status["status"]["booted"]["image"]
expected = {"image": "localhost/bootc-gnome:local", "transport": "registry"}
for source in (booted["image"], status["spec"]["image"]):
    if any(source.get(key) != value for key, value in expected.items()):
        sys.exit(f"Unexpected image reference: {source}")
if booted["imageDigest"] != sys.argv[1]:
    sys.exit(f"Expected ISO digest {sys.argv[1]}, booted {booted['imageDigest']}")
print(f"PASS: booted {expected['image']} at {sys.argv[1]}")
