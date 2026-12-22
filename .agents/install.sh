#!/usr/bin/env bash
set -euo pipefail

GODOT_VERSION="4.7.2"
GODOT_TAG="${GODOT_VERSION}-stable"
GODOT_TEMPLATE_VER="${GODOT_VERSION}.stable"
BIN_DIR="${HOME}/.local/bin"
GODOT_BIN="${BIN_DIR}/Godot_v${GODOT_TAG}_linux.x86_64"
TEMPLATE_DIR="${HOME}/.local/share/godot/export_templates/${GODOT_TEMPLATE_VER}"
CONFIG_DIR="${HOME}/.config/godot"
EDITOR_SETTINGS="${CONFIG_DIR}/editor_settings-4.7.tres"
ANDROID_DIR="${HOME}/.android"
DEBUG_KEYSTORE="${ANDROID_DIR}/debug.keystore"
BASE_URL="https://github.com/godotengine/godot/releases/download/${GODOT_TAG}"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

if ! command -v curl >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
  if command -v sudo >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
    sudo env DEBIAN_FRONTEND=noninteractive apt-get update -y
    sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl unzip ca-certificates
  else
    echo "Error: curl and unzip are required." >&2
    exit 1
  fi
fi

mkdir -p "${BIN_DIR}" "${HOME}/.local/share/godot/export_templates" "${CONFIG_DIR}" "${ANDROID_DIR}"

if [ -f "${HOME}/.bashrc" ]; then
  sed -i '/case \$- in/,/esac/d' "${HOME}/.bashrc" 2>/dev/null || true
  grep -qxF 'export PATH="$HOME/.local/bin:$PATH"' "${HOME}/.bashrc" || echo 'export PATH="$HOME/.local/bin:$PATH"' >> "${HOME}/.bashrc"
fi
export PATH="${BIN_DIR}:${PATH}"

need_godot=1
if [ -x "${GODOT_BIN}" ] && "${GODOT_BIN}" --version 2>/dev/null | grep -q "^${GODOT_TEMPLATE_VER}"; then
  need_godot=0
fi

if [ "${need_godot}" -eq 1 ]; then
  echo "Installing Godot ${GODOT_TAG}..."
  curl -fSL -o "${tmp_dir}/godot.zip" "${BASE_URL}/Godot_v${GODOT_TAG}_linux.x86_64.zip"
  unzip -o -q "${tmp_dir}/godot.zip" -d "${BIN_DIR}"
  chmod +x "${GODOT_BIN}"
fi
ln -sfn "${GODOT_BIN}" "${BIN_DIR}/godot"
ln -sfn "${GODOT_BIN}" "${BIN_DIR}/godot4"

need_templates=1
if [ -f "${TEMPLATE_DIR}/version.txt" ] && [ -f "${TEMPLATE_DIR}/android_source.zip" ] \
  && grep -q "^${GODOT_TEMPLATE_VER}$" "${TEMPLATE_DIR}/version.txt"; then
  need_templates=0
fi

if [ "${need_templates}" -eq 1 ]; then
  echo "Installing Godot ${GODOT_TAG} export templates..."
  curl -fSL -o "${tmp_dir}/templates.tpz" "${BASE_URL}/Godot_v${GODOT_TAG}_export_templates.tpz"
  mkdir -p "${tmp_dir}/templates"
  unzip -q "${tmp_dir}/templates.tpz" -d "${tmp_dir}/templates"
  rm -rf "${TEMPLATE_DIR}"
  mv "${tmp_dir}/templates/templates" "${TEMPLATE_DIR}"
fi

if [ ! -f "${DEBUG_KEYSTORE}" ] && command -v keytool >/dev/null 2>&1; then
  keytool -genkey -v -keystore "${DEBUG_KEYSTORE}" \
    -storepass android -alias androiddebugkey -keypass android \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
fi

if [ ! -f "${EDITOR_SETTINGS}" ]; then
  android_sdk="${ANDROID_HOME:-/opt/android-sdk}"
  java_sdk="${JAVA_HOME:-/usr/lib/jvm/java-21-openjdk-amd64}"
  {
    echo '[gd_resource type="EditorSettings" format=3]'
    echo ''
    echo '[resource]'
    if [ -d "${android_sdk}" ]; then
      echo "export/android/android_sdk_path = \"${android_sdk}\""
    fi
    if [ -f "${DEBUG_KEYSTORE}" ]; then
      echo "export/android/debug_keystore = \"${DEBUG_KEYSTORE}\""
      echo 'export/android/debug_keystore_user = "androiddebugkey"'
      echo 'export/android/debug_keystore_pass = "android"'
    fi
    if [ -d "${java_sdk}" ]; then
      echo "export/android/java_sdk_path = \"${java_sdk}\""
    fi
  } > "${EDITOR_SETTINGS}"
fi

if [ -f "project.godot" ] && [ -f "${TEMPLATE_DIR}/android_source.zip" ]; then
  if [ ! -f "android/build/build.gradle" ] || [ ! -f "android/.build_version" ] \
    || [ "$(cat android/.build_version 2>/dev/null || true)" != "${GODOT_TEMPLATE_VER}" ]; then
    mkdir -p android/build
    unzip -o -q "${TEMPLATE_DIR}/android_source.zip" -d android/build/
    echo "${GODOT_TEMPLATE_VER}" > android/.build_version
  fi
fi

if ! command -v gdlint >/dev/null 2>&1 && command -v pipx >/dev/null 2>&1; then
  pipx install gdtoolkit >/dev/null
fi

if [ -f "project.godot" ] && [ ! -d ".godot/imported" ]; then
  "${BIN_DIR}/godot" --headless --path . --import
fi

echo "Setup complete: $("${BIN_DIR}/godot" --version)"
