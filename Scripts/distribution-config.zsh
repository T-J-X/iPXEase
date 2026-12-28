# Shared by the distribution entrypoints. Sourcing this file has no side effects.
ipxease_require_build_number() {
  local build="$1"
  if [[ ! "$build" =~ '^[1-9][0-9]*$' ]]; then
    echo "BUILD_NUMBER must be a positive monotonic integer." >&2
    return 64
  fi
  # StudioBuildNumber reads UInt64 components. Compare decimal strings
  # without converting a valid unsigned build to signed shell arithmetic.
  local LC_ALL=C maximum_build=18446744073709551615
  if (( ${#build} > ${#maximum_build} )) ||
      { (( ${#build} == ${#maximum_build} )) && [[ "$build" > "$maximum_build" ]]; }; then
    echo "Build number exceeds the native updater limit of $maximum_build." >&2
    return 64
  fi
}

ipxease_distribution_version() {
  local project="$1" version="$2" build="$3"
  if [[ -z "$version" ]]; then
    version="$(/usr/bin/awk '$1 == "MARKETING_VERSION:" { gsub(/"/, "", $2); print $2 }' "$project")" || return
  fi
  if [[ -z "$build" ]]; then
    build="$(/usr/bin/awk '$1 == "CURRENT_PROJECT_VERSION:" { gsub(/"/, "", $2); print $2 }' "$project")" || return
  fi
  if [[ ! "$version" =~ '^[0-9]+(\.[0-9]+){1,2}(-[A-Za-z0-9]+([.-][A-Za-z0-9]+)*)?$' ]]; then
    echo "Expected a dotted marketing version." >&2
    return 64
  fi
  ipxease_require_build_number "$build" || return
  reply=("$version" "$build")
}

# These operator-provided URLs also appear in quoted YAML and Ruby strings.
ipxease_require_https() {
  local url="$1" name="$2"
  if [[ ! "$url" =~ '^https://([A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?\.)*[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(/[A-Za-z0-9._~-]+)*/?$' ||
        "$url/" == */../* || "$url/" == */./* ]]; then
    echo "Set $name to an HTTPS URL with a hostname and optional plain path." >&2
    return 64
  fi
}

ipxease_release_urls() {
  ipxease_require_https "${SPARKLE_FEED_URL:-}" SPARKLE_FEED_URL || return
  ipxease_require_https "${DOWNLOAD_URL_PREFIX:-}" DOWNLOAD_URL_PREFIX || return
  ipxease_require_https "${CASK_HOMEPAGE_URL:-}" CASK_HOMEPAGE_URL || return
}

# XcodeGen and package resolution can change tracked inputs during a build.
# Capture the source commit on the first call and require it on later calls.
ipxease_require_release_source() {
  local project="$1" expected="${2:-}" top revision changes
  top="$(git -C "$project" rev-parse --show-toplevel)" || return
  revision="$(git -C "$project" rev-parse --verify 'HEAD^{commit}')" || return
  changes="$(git -C "$project" status --porcelain=v1 --untracked-files=all)" || return
  if [[ "$top" != "$project" || -z "$revision" || -n "$changes" ]]; then
    echo "Release requires a clean, committed Git working tree." >&2
    return 65
  fi
  if [[ -n "$expected" && "$revision" != "$expected" ]]; then
    echo "The checked-out commit changed during release preparation." >&2
    return 65
  fi
  REPLY="$revision"
}
