#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
scheme_path="$project_root/PXEStudio.xcodeproj/xcshareddata/xcschemes/IPXease.xcscheme"
temporary_root="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/pxease-scheme.XXXXXX")"
xcodegen_bin="$(command -v xcodegen || true)"
trap 'rm -rf -- "$temporary_root"' EXIT HUP INT TERM

[[ -x "$xcodegen_bin" ]] || {
  echo "xcodegen is required to verify the generated scheme." >&2
  exit 69
}

cd "$project_root"
/usr/bin/env "$xcodegen_bin" generate --spec "$project_root/project.yml"
/usr/bin/ditto --norsrc --noextattr "$project_root/PXEStudio.xcodeproj" "$temporary_root/first.xcodeproj"
/usr/bin/env "$xcodegen_bin" generate --spec "$project_root/project.yml"

if ! /usr/bin/diff -ruN "$temporary_root/first.xcodeproj" "$project_root/PXEStudio.xcodeproj" >/dev/null; then
  echo "XcodeGen output is not deterministic across two consecutive generations." >&2
  exit 65
fi

[[ -f "$scheme_path" ]] || {
  echo "Generated shared scheme is missing: $scheme_path" >&2
  exit 66
}

launch_section="$(/usr/bin/sed -n '/<LaunchAction/,/<\/LaunchAction>/p' "$scheme_path")"
profile_section="$(/usr/bin/sed -n '/<ProfileAction/,/<\/ProfileAction>/p' "$scheme_path")"
test_macro_section="$(/usr/bin/sed -n '/<TestAction/,/<Testables>/p' "$scheme_path")"
for section_name in launch_section profile_section test_macro_section; do
  section="${(P)section_name}"
  if ! /usr/bin/printf '%s\n' "$section" | /usr/bin/grep -Fq 'BlueprintName = "PXEStudioApp"'; then
    echo "Generated scheme ${section_name} does not target PXEStudioApp." >&2
    exit 65
  fi
  if /usr/bin/printf '%s\n' "$section" | /usr/bin/grep -Fq 'BlueprintName = "PXEHTTPServer"'; then
    echo "Generated scheme ${section_name} still targets PXEHTTPServer." >&2
    exit 65
  fi
done

python3 - "$project_root/PXEStudio.xcodeproj/project.pbxproj" <<'PY'
import json
import subprocess
import sys

project = json.loads(subprocess.check_output([
    "/usr/bin/plutil", "-convert", "json", "-o", "-", sys.argv[1]
]))
objects = project["objects"]
targets = [value for value in objects.values()
           if value.get("isa") == "PBXNativeTarget"
           and value.get("name") == "PXEStudioUITests"]
if len(targets) != 1:
    raise SystemExit("Expected one generated UI test target.")
configurations = objects[targets[0]["buildConfigurationList"]]["buildConfigurations"]
for identifier in configurations:
    configuration = objects[identifier]
    if configuration["buildSettings"].get("CODE_SIGN_ENTITLEMENTS") != "Resources/Tests/PXEStudioUITests.entitlements":
        raise SystemExit(f"UI test runner entitlements missing in {configuration['name']}.")
print("Generated UI test configurations preserve the runner-only automation entitlements.")
PY

echo "Generated scheme is deterministic and targets PXEStudioApp for run, profile, and test macro expansion."
