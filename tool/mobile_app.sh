# shellcheck shell=bash
# mobile_app <root> <dir> <name> <android|ios> <dependencies>: generates in
# <dir>, an ignored build folder, a Flutter app that uses the workspace's
# packages. The caller puts the code in <dir>/lib/main.dart. <dependencies>
# are lines of YAML.
#
# The project is generated and not committed: outside the workspace
# the build hook takes the published library, as in any app, and not the
# host's (root pubspec.yaml). It resolves with the workspace's pubspec.lock.
mobile_app() {
  local root=$1 dir=$2 name=$3 platform=$4 dependencies=$5
  flutter create --no-pub --platforms="$platform" --org io.github.alonsomcarlos \
    --project-name "$name" "$dir" >/dev/null
  rm -rf "$dir/test" "$dir/analysis_options.yaml"
  cat >"$dir/pubspec.yaml" <<PUBSPEC
name: $name
publish_to: none
environment:
  sdk: ^3.11.0
dependencies:
  flutter:
    sdk: flutter
$dependencies
dependency_overrides:
  ghostty_dart:
    path: $root/packages/ghostty_dart
  ghostty_dart_flutter:
    path: $root/packages/ghostty_dart_flutter
PUBSPEC
  cp "$root/pubspec.lock" "$dir/pubspec.lock"
  (cd "$dir" && flutter pub get >/dev/null)
  if [ -n "$(comm -13 <(_hosted "$root/pubspec.lock") <(_hosted "$dir/pubspec.lock"))" ]; then
    echo "error: $name resolved packages that pubspec.lock does not have" >&2
    return 1
  fi
}

_hosted() { awk '/^  [a-z_0-9]+:$/ { name = $1 } /^      sha256:/ { print name, $2 }' "$1" | sort; }
