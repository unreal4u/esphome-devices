#!/usr/bin/env bash
# Builds a device config as it was at one or more commits, so the resulting config hash can be
# compared with the hash the running firmware reports in its HA "version" sensor. A match proves
# which config the device was flashed with; a mismatch means the repo is not what runs on it.
set -euo pipefail

if [[ $# -lt 3 ]]; then
	echo "Usage: $0 <device-config.yaml> <esphome-version> <commit>..." >&2
	echo "Example: $0 binary-clock.yaml 2026.8.0 418a8ea 3266b8e" >&2
	echo "Set SECRETS_FILE to build with another secrets.yaml than config/secrets.yaml" >&2
	exit 1
fi

readonly DEVICE_CONFIG="$1"
readonly ESPHOME_VERSION="$2"
shift 2

REPO_DIR="$(git rev-parse --show-toplevel)"
readonly REPO_DIR
readonly WORK_DIR="${HOME}/esphome-config-hash-check"
readonly LOG_DIR="${WORK_DIR}/logs"
readonly SECRETS_FILE="${SECRETS_FILE:-${REPO_DIR}/config/secrets.yaml}"

remove_secret_copies() {
	find "${WORK_DIR}" -name secrets.yaml -delete 2>/dev/null || true
}
trap remove_secret_copies EXIT

config_dir_in_snapshot() {
	local snapshot="$1"
	if [[ -f "${snapshot}/config/${DEVICE_CONFIG}" ]]; then
		echo "${snapshot}/config"
	else
		echo "${snapshot}"
	fi
}

build_commit() {
	local commit="$1"
	local snapshot="${WORK_DIR}/${commit}"
	local log="${LOG_DIR}/${DEVICE_CONFIG%.yaml}-${commit}.log"
	local config_dir

	rm -rf "${snapshot}"
	mkdir -p "${snapshot}" "${LOG_DIR}"
	git -C "${REPO_DIR}" archive "${commit}" | tar -x -C "${snapshot}"
	config_dir="$(config_dir_in_snapshot "${snapshot}")"
	cp "${SECRETS_FILE}" "${config_dir}/secrets.yaml"

	echo "=== ${commit}: building, full log in ${log}"
	if docker run --rm -v "${config_dir}:/config" "esphome/esphome:${ESPHOME_VERSION}" \
		compile "/config/${DEVICE_CONFIG}" >"${log}" 2>&1; then
		grep -o 'config_hash=0x[0-9a-f]*' "${log}"
	else
		echo "Build failed, last lines:"
		tail -n 30 "${log}"
	fi
}

for commit in "$@"; do
	build_commit "${commit}"
done
