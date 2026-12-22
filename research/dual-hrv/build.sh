#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")" && pwd)"
sdk="${CONNECTIQ_SDK:-$(cat "$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg")}"
key="${CONNECTIQ_KEY:-$root/../../developer_key.der}"
if [[ ! -x "$sdk/bin/monkeyc" || ! -f "$key" ]]; then
    echo "Set CONNECTIQ_SDK and CONNECTIQ_KEY to your SDK and DER signing key." >&2
    exit 2
fi
device="${1:-fenix7pro}"
target=PairTest
jungle="$root/monkey.jungle"
options=(-w -l 2)
case "${2:-live}" in
    live) options+=(-r) ;;
    replay|gap|duplicate)
        jungle="$jungle;$root/sim.jungle"
        if [[ "$2" == replay ]]; then
            target=PairSim
        elif [[ "$2" == duplicate ]]; then
            target=PairDuplicate
            jungle="$jungle;$root/duplicate.jungle"
        else
            target=PairGap
            jungle="$jungle;$root/gap.jungle"
        fi ;;
    *) echo "usage: $0 [device] [live|replay|gap|duplicate]" >&2; exit 2 ;;
esac
mkdir -p "$root/bin"
"$sdk/bin/monkeyc" -d "$device" -f "$jungle" -y "$key" \
    "${options[@]}" -o "$root/bin/$target-$device.prg"
