#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
usage: render_server_config.sh --rm rm-a|rm-b --runtime-root DIR --output FILE
       [--address ADDRESS] [--template FILE]

DIR must use the source-first package layout:
  DIR/RM/target-config.json
  DIR/RM/p4info/p4fab.p4info.json
EOF
}

repo=$(cd "$(dirname "$0")/../.." && pwd)
template=$repo/p4runtime/server/config/server-p4fab-rm-a.yaml.example
rm_name=
runtime_root=
output=
address=127.0.0.1

while (($#)); do
  case $1 in
    --rm) (($# >= 2)) || { usage >&2; exit 2; }; rm_name=$2; shift 2 ;;
    --runtime-root) (($# >= 2)) || { usage >&2; exit 2; }; runtime_root=$2; shift 2 ;;
    --output) (($# >= 2)) || { usage >&2; exit 2; }; output=$2; shift 2 ;;
    --address) (($# >= 2)) || { usage >&2; exit 2; }; address=$2; shift 2 ;;
    --template) (($# >= 2)) || { usage >&2; exit 2; }; template=$2; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ $rm_name == rm-a || $rm_name == rm-b ]] || {
  echo 'ERROR: --rm must be rm-a or rm-b' >&2; exit 2;
}
[[ -n $runtime_root && -n $output ]] || { echo 'ERROR: --runtime-root and --output are required' >&2; exit 2; }
[[ $address =~ ^[A-Za-z0-9:.%_-]+$ ]] || { echo 'ERROR: unsafe server address' >&2; exit 2; }
[[ -f $template ]] || { echo "ERROR: template missing: $template" >&2; exit 3; }
[[ -d $runtime_root ]] || { echo "ERROR: runtime root missing: $runtime_root" >&2; exit 3; }
runtime_root=$(realpath "$runtime_root")
target_config=$runtime_root/$rm_name/target-config.json
p4info=$runtime_root/$rm_name/p4info/p4fab.p4info.json
for file in "$target_config" "$p4info"; do
  [[ -s $file ]] || { echo "ERROR: matching runtime input missing: $file" >&2; exit 3; }
  python3 -m json.tool "$file" >/dev/null
  [[ $file != *$'\n'* && $file != *@* ]] || { echo "ERROR: unsupported path: $file" >&2; exit 3; }
done
[[ ! -e $output ]] || { echo "ERROR: refusing to overwrite $output" >&2; exit 4; }
output_parent=$(dirname "$output")
[[ -d $output_parent ]] || { echo "ERROR: output directory missing: $output_parent" >&2; exit 4; }

rendered=$(<"$template")
rendered=${rendered//@SERVER_ADDRESS@/$address}
rendered=${rendered//@TARGET_CONFIG@/$target_config}
rendered=${rendered//@P4INFO@/$p4info}
[[ $rendered != *'@SERVER_ADDRESS@'* && $rendered != *'@TARGET_CONFIG@'* && $rendered != *'@P4INFO@'* ]] || {
  echo 'ERROR: unresolved template placeholder' >&2; exit 5;
}
printf '%s\n' "$rendered" >"$output"

cat <<EOF
P4RUNTIME_SERVER_CONFIG_PASS
rm=$rm_name
output=$(realpath "$output")
target_config_sha256=$(sha256sum "$target_config" | awk '{print $1}')
p4info_sha256=$(sha256sum "$p4info" | awk '{print $1}')
EOF
