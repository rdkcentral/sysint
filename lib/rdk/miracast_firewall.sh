#!/bin/bash
##############################################################################
# If not stated otherwise in this file or this component's LICENSE file the
# following copyright and licenses apply:
#
# Copyright 2020 RDK Management
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
##############################################################################

# Opens/closes the firewall ports used by the MiracastService plugin.
# Usage: miracast_firewall.sh enable|disable
#   7236 tcp - RTSP session communication
#   1990 udp - UDP streaming for Mirroring
#   67   udp - DHCP server for clients on the P2P group interface

if [ ! -f /etc/os-release ]; then
    IPV4_BIN_PATH=/sbin/iptables
else
    IPV4_BIN_PATH=/usr/sbin/iptables
fi

[ -x "$IPV4_BIN_PATH" ] || exit 1

RULES=(
    "-p tcp -s 192.168.0.0/16 --dport 7236 -j ACCEPT"
    "-i p2p+ -p udp --dport 67 -j ACCEPT"
    "-p udp -s 192.168.0.0/16 --dport 1990 -j ACCEPT"
)

rc=0
case "$1" in
    enable)
        for rule in "${RULES[@]}"; do
            # shellcheck disable=SC2086
            "$IPV4_BIN_PATH" -w -C INPUT $rule 2>/dev/null || "$IPV4_BIN_PATH" -w -I INPUT $rule || rc=1
        done
        ;;
    disable)
        for rule in "${RULES[@]}"; do
            # Remove every duplicate so a repeated enable can never leave a rule behind
            # shellcheck disable=SC2086
            while "$IPV4_BIN_PATH" -w -C INPUT $rule 2>/dev/null; do
                "$IPV4_BIN_PATH" -w -D INPUT $rule || { rc=1; break; }
            done
        done
        ;;
    *)
        echo "Usage: $0 enable|disable" >&2
        exit 2
        ;;
esac
exit $rc
