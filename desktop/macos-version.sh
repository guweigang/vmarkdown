# Source before building or checking a disk image. Keep the prerelease suffix in the
# artifact name and About screen, and use Apple's candidate suffix in the build.
version=$(sed -nE "s/^[[:space:]]*version:[[:space:]]*'([^']+)'.*/\1/p" "$(dirname "${BASH_SOURCE[0]}")/../v.mod")
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-(rc|alpha)\.[1-9][0-9]?)?$ ]]; then
  echo "Invalid MarkDocX version: $version" >&2
  return 1
fi
short_version="${version%%-*}"
build_version="$short_version"
if [[ "$version" == *-alpha.* ]]; then
  build_version="${short_version}a${version##*.}"
elif [[ "$version" != "$short_version" ]]; then
  build_version="${short_version}fc${version##*.}"
fi
