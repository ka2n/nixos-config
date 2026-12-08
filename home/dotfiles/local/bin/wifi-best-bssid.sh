set -euo pipefail

export LC_ALL=C

usage() {
  printf 'Usage: wifi-best-bssid [MIN_SIGNAL]\n'
  printf 'Pin the current Wi-Fi connection to its best eligible BSSID.\n'
  printf 'Prefers higher frequency bands (6GHz > 5GHz > 2.4GHz), then rate and signal.\n'
  printf 'MIN_SIGNAL defaults to 50 and must be an integer from 0 to 100.\n'
}

case "${1-}" in
  -h|--help)
    usage
    exit 0
    ;;
esac

if (( $# > 1 )); then
  usage >&2
  exit 2
fi

min_signal=${1:-50}
if [[ ! $min_signal =~ ^[0-9]+$ ]] || (( 10#$min_signal > 100 )); then
  printf 'wifi-best-bssid: MIN_SIGNAL must be an integer from 0 to 100\n' >&2
  exit 2
fi

nmcli=@nmcli@
device=
while IFS= read -r line; do
  candidate=${line%%:*}
  rest=${line#*:}
  type=${rest%%:*}
  state=${rest#*:}
  if [[ $type == wifi && $state == connected ]]; then
    device=$candidate
    break
  fi
done < <("$nmcli" --terse --escape no --fields DEVICE,TYPE,STATE device status)

if [[ -z $device ]]; then
  printf 'wifi-best-bssid: no connected Wi-Fi device found\n' >&2
  exit 1
fi

uuid=$("$nmcli" --get-values GENERAL.CON-UUID device show "$device")
if [[ -z $uuid || $uuid == -- ]]; then
  printf 'wifi-best-bssid: could not determine the active connection UUID for %s\n' "$device" >&2
  exit 1
fi

ssid=$("$nmcli" --terse --escape no --get-values 802-11-wireless.ssid connection show uuid "$uuid")
if [[ -z $ssid ]]; then
  printf 'wifi-best-bssid: could not determine the current SSID for %s\n' "$device" >&2
  exit 1
fi

key_mgmt=$("$nmcli" --terse --escape no --get-values 802-11-wireless-security.key-mgmt connection show uuid "$uuid")

if ! scan=$("$nmcli" --terse --escape no --fields IN-USE,FREQ,RATE,SIGNAL,CHAN,SECURITY,BSSID,SSID device wifi list --rescan yes ifname "$device"); then
  printf 'wifi-best-bssid: could not rescan and list access points on %s\n' "$device" >&2
  exit 1
fi

printf 'BSSIDs for %s on %s (minimum signal: %s):\n' "$ssid" "$device" "$min_signal"
printf '%-17s  %-6s  %-9s  %-12s  %6s  %7s  %s\n' BSSID BAND FREQ RATE SIGNAL CHANNEL CURRENT

best_bssid=
best_band=-1
best_band_label=
best_rate=-1
best_rate_label=
best_signal=-1
current_bssid=
skipped_6g_wpa2=0

while IFS= read -r line; do
  in_use=${line%%:*}
  rest=${line#*:}
  freq=${rest%%:*}
  rest=${rest#*:}
  rate=${rest%%:*}
  rest=${rest#*:}
  signal=${rest%%:*}
  rest=${rest#*:}
  channel=${rest%%:*}
  rest=${rest#*:}
  security=${rest%%:*}
  rest=${rest#*:}

  if (( ${#rest} < 18 )) || [[ ${rest:17:1} != : ]]; then
    continue
  fi
  bssid=${rest:0:17}
  found_ssid=${rest:18}
  [[ $found_ssid == "$ssid" ]] || continue

  freq_mhz=0
  if [[ $freq =~ ^([0-9]+) ]]; then
    freq_mhz=$((10#${BASH_REMATCH[1]}))
  fi

  band_rank=0
  band_label="?"
  if (( freq_mhz >= 5925 )); then
    band_rank=3
    band_label="6GHz"
  elif (( freq_mhz >= 4900 )); then
    band_rank=2
    band_label="5GHz"
  elif (( freq_mhz > 0 )); then
    band_rank=1
    band_label="2.4GHz"
  fi

  marker=
  if [[ $in_use == "*" ]]; then
    marker="*"
    current_bssid=$bssid
  fi
  printf '%-17s  %-6s  %-9s  %-12s  %6s  %7s  %s\n' \
    "$bssid" "$band_label" "$freq" "$rate" "$signal" "$channel" "$marker"

  [[ $signal =~ ^[0-9]+$ ]] || continue
  (( 10#$signal >= 10#$min_signal )) || continue

  # 6GHz mandates WPA3 (SAE / OWE / Enterprise); skip if the profile is WPA2-PSK only.
  if (( band_rank == 3 )) && [[ $key_mgmt == wpa-psk ]]; then
    skipped_6g_wpa2=1
    continue
  fi

  # nmcli often reports 0 Mbit/s for 6GHz APs; treat non-numeric or 0 as 0 and rank by band first.
  rate_value=0
  if [[ $rate =~ ^([0-9]+)(\.([0-9]+))?([[:space:]]|$) ]]; then
    rate_whole=${BASH_REMATCH[1]}
    rate_fraction=${BASH_REMATCH[3]-}
    rate_fraction=${rate_fraction}000
    rate_value=$((10#$rate_whole * 1000 + 10#${rate_fraction:0:3}))
  fi
  signal_value=$((10#$signal))

  if (( band_rank > best_band \
     || (band_rank == best_band && rate_value > best_rate) \
     || (band_rank == best_band && rate_value == best_rate && signal_value > best_signal) )); then
    best_bssid=$bssid
    best_band=$band_rank
    best_band_label=$band_label
    best_rate=$rate_value
    best_rate_label=$rate
    best_signal=$signal_value
  fi
done <<< "$scan"

if (( skipped_6g_wpa2 )); then
  printf 'Note: skipped 6GHz BSSID(s) because this profile uses key-mgmt=wpa-psk (reconnect with WPA3/SAE to use 6GHz).\n' >&2
fi

if [[ -z $best_bssid ]]; then
  printf 'wifi-best-bssid: no BSSID for %s meets the signal threshold %s\n' "$ssid" "$min_signal" >&2
  exit 1
fi

pinned_bssid=$("$nmcli" --terse --escape no --get-values 802-11-wireless.bssid connection show uuid "$uuid")
pinned_band=$("$nmcli" --terse --escape no --get-values 802-11-wireless.band connection show uuid "$uuid")

if [[ $current_bssid == "$best_bssid" ]]; then
  if [[ $pinned_bssid != "$best_bssid" || -n $pinned_band ]]; then
    "$nmcli" connection modify uuid "$uuid" 802-11-wireless.band "" 802-11-wireless.bssid "$best_bssid"
  fi
  printf 'Selected %s (%s, %s, signal %s); already connected and profile is pinned.\n' \
    "$best_bssid" "$best_band_label" "$best_rate_label" "$best_signal"
  exit 0
fi

printf 'Selecting %s (%s, %s, signal %s)...\n' \
  "$best_bssid" "$best_band_label" "$best_rate_label" "$best_signal"
restore_pin() {
  "$nmcli" connection modify uuid "$uuid" 802-11-wireless.band "$pinned_band" 802-11-wireless.bssid "$pinned_bssid" >/dev/null 2>&1 || true
}

"$nmcli" connection modify uuid "$uuid" 802-11-wireless.band "" 802-11-wireless.bssid "$best_bssid"
trap restore_pin EXIT INT TERM
if ! "$nmcli" connection up uuid "$uuid" ifname "$device" ap "$best_bssid"; then
  printf 'wifi-best-bssid: failed to activate %s; restoring previous BSSID/band setting\n' "$best_bssid" >&2
  exit 1
fi
trap - EXIT INT TERM
printf 'Connected to %s (%s) and pinned the profile.\n' "$best_bssid" "$best_band_label"
