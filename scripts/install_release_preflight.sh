#!/usr/bin/env bash
# Is the place of this package ID on the KR260 free, or does it hold exactly the same intact package?
# make runtime-install sends this file to "bash -s" over SSH before anything else.  It only reads.
# target/p4fab-load asks the same about an existing release, but only after the Server stop and PREPARE.
# The rules for ~/p4fab-runtime itself are those of target/install_runtime_remote.sh, which applies them after the transfer.
#
#   usage: install_release_preflight.sh PACKAGE-ID SHA256-OF-SHA256SUMS      (as the target user)
#
# Prints exactly one line "P4FAB_RELEASE_CHECK <answer>".  Only "absent" and "same" allow an install:
#   absent | same | different | damaged <reason> | unusable <reason>
# No such line (lost connection, missing command) is not an answer, and the install stops as well.
set -uo pipefail; export LC_ALL=C
answer() { echo "P4FAB_RELEASE_CHECK $*"; exit 0; }

runtime_root() {   # an existing one; the loader refuses it for the same reasons, whatever it contains
  local root=$1 me mode x; me=$(id -un)
  [[ -O $root ]] || answer "unusable $root is not owned by $me"
  [[ -r $root && -w $root && -x $root ]] || answer "unusable $root is not readable, writable and searchable by $me"
  mode=$(stat -c %a -- "$root") && [[ $mode =~ ^[0-7]+$ ]] || answer "unusable the mode of $root cannot be read"
  (( (8#$mode & 2) == 0 )) || answer "unusable $root is writable by everyone"
  for x in releases servers server-configs server-logs; do
    [[ ! -e $root/$x && ! -L $root/$x ]] || [[ -d $root/$x && ! -L $root/$x ]] || answer "unusable $root/$x is not a real directory"
  done
  [[ ! -e $root/current || -L $root/current ]] || answer "unusable $root/current is not a symbolic link"
}

main() {   # a function, so that a partly received script does nothing
  local id=$1 want=$2 dir=$HOME name names sums
  [[ -O $dir ]] || answer "unusable $dir is not owned by $(id -un)"
  # The same path as in p4fab-load: $HOME/p4fab-runtime/releases/<package ID>.
  for name in p4fab-runtime releases "$id"; do
    # Look into the parent: "test -e" is also false when a directory may not be read.
    [[ -r $dir && -x $dir ]] && names=$(ls -A -- "$dir") || answer "unusable $dir cannot be read"
    if ! grep -qxF -- "$name" <<<"$names"; then
      [[ -w $dir ]] || answer "unusable $dir is not writable"    # the loader has to create $name here
      answer absent
    fi
    dir=$dir/$name
    [[ -d $dir && ! -L $dir ]] || answer "unusable $dir is not a real directory"
    [[ $name != p4fab-runtime ]] || runtime_root "$dir"
  done
  [[ -r $dir && -x $dir ]] || answer "unusable $dir cannot be read"
  sums=$dir/SHA256SUMS
  [[ -f $sums && ! -L $sums ]] || answer "damaged SHA256SUMS is missing"
  [[ -r $sums ]] || answer "damaged SHA256SUMS cannot be read"
  [[ -s $sums ]] || answer "damaged SHA256SUMS is empty"
  (cd -- "$dir" && sha256sum --check --strict --quiet SHA256SUMS) >&2 || answer "damaged files do not match SHA256SUMS"
  sums=$(sha256sum < "$sums") || answer "damaged SHA256SUMS cannot be read"
  [[ ${sums%% *} == "$want" ]] || answer different
  [[ -x $dir/table_reset ]] || answer "damaged table_reset is not executable"   # needed right after the FPGA load
  answer same
}
[[ $# == 2 && $1 =~ ^[0-9a-f]{64}-r[1-9][0-9]*$ && $2 =~ ^[0-9a-f]{64}$ && -n ${HOME:-} ]] || { echo "install_release_preflight: invalid arguments" >&2; exit 2; }
main "$@"
