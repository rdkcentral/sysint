#!/bin/sh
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


. /etc/include.properties
. /etc/device.properties

usage()
{
  echo "USAGE:   startTunnel.sh {start|stop} {args}"
}

# Shared argument validators; never continue without them
if [ ! -f /lib/rdk/tunnelUtils.sh ]; then
    echo "Error: /lib/rdk/tunnelUtils.sh not found" >&2
    exit 1
fi
. /lib/rdk/tunnelUtils.sh

# SIGKILL the PID in rssh.pid only if it is numeric and still an ssh client
kill_rssh()
{
    _pidfile=$1
    [ -f "$_pidfile" ] && [ ! -L "$_pidfile" ] && [ -O "$_pidfile" ] || return 1
    { read -r _pid < "$_pidfile" || [ -n "$_pid" ]; } 2>/dev/null
    is_pid "$_pid" || return 1
    case "$(cat "/proc/$_pid/comm" 2>/dev/null)" in
        ssh|dbclient|dropbear*) kill -9 "$_pid" ;;
        *) return 1 ;;
    esac
}

if [ $# -lt 1 ]; then
   usage
   exit 1
fi

oper=$1
shift

case $oper in 
           h)
             usage
             exit 1
             ;;
           start)
             if [ ! -f /usr/bin/GetConfigFile ];then
                 echo "Error: GetConfigFile Not Found"
                 exit 127
             fi

             # Re-split exactly as the unquoted $* did, but without globbing
             args="$*"
             set -f
             set -- $args
             if ! is_ssh_args "$@"; then
                 echo "Error: invalid ssh arguments" >&2
                 exit 1
             fi

             KEY_FILE=/tmp/webpa-user
             trap 'rm -f "$KEY_FILE"' EXIT
             # A signal must end the script, not just remove the key and carry on
             trap 'exit 1' INT TERM
             # Create the key file exclusively with mode 600 before GetConfigFile
             # fills it, so it cannot be pre-created, linked or read by others.
             rm -f "$KEY_FILE"
             if ! ( umask 077; set -C; : > "$KEY_FILE" ) 2>/dev/null || [ ! -O "$KEY_FILE" ] || [ -L "$KEY_FILE" ]; then
                 echo "Error: unable to create key file securely" >&2
                 exit 1
             fi
             if ! GetConfigFile "$KEY_FILE" || [ ! -s "$KEY_FILE" ]; then
                 echo "Error: unable to obtain key file" >&2
                 exit 1
             fi
             /usr/bin/ssh -i "$KEY_FILE" "$@"
             rm -f "$KEY_FILE"
             exit 1
             ;;
           stop)
             kill_rssh /var/tmp/rssh.pid || echo "Warning: rssh.pid not trusted or process not an ssh client, not killing" >&2
             rm -f /var/tmp/rssh.pid
             exit 1
             ;;
           *)
             usage
             exit 1
esac
