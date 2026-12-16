#!/bin/busybox sh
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

# Purpose: Script to Initiate SSH Session
# Scope: RDK devices
# Usage: Run as a systemd service

. /etc/include.properties
. /etc/device.properties
if [ "$DEVICE_TYPE" = "mediaclient" ]; then
     . /lib/rdk/utils.sh
fi
if [ -f /etc/mount-utils/getConfigFile.sh ];then
      # getConfigFile only generates the fixed /tmp/.dropbear/dropcfg{1,2} paths, so the
      # directory stays in /tmp: discard a symlink or foreign-owned one and verify the result
      DROPBEAR_DIR="/tmp/.dropbear"
      if [ -L "$DROPBEAR_DIR" ] || { [ -e "$DROPBEAR_DIR" ] && [ ! -O "$DROPBEAR_DIR" ]; }; then
          rm -rf "$DROPBEAR_DIR"
      fi
      if ! ( umask 077; mkdir -p "$DROPBEAR_DIR" ) 2>/dev/null || [ -L "$DROPBEAR_DIR" ] || [ ! -d "$DROPBEAR_DIR" ] || [ ! -O "$DROPBEAR_DIR" ] || ! chmod 700 "$DROPBEAR_DIR" 2>/dev/null; then
          exit 1
      fi
      . /etc/mount-utils/getConfigFile.sh

      DROPBEAR_PARAMS_1="$DROPBEAR_DIR/dropcfg1"
      DROPBEAR_PARAMS_2="$DROPBEAR_DIR/dropcfg2"

      getConfigFile $DROPBEAR_PARAMS_1

      if [ ! -f "$DROPBEAR_PARAMS_1" ]; then
        echo "Dropbear param 1: $DROPBEAR_PARAMS_1 generation failure"
        exit 127
      fi

      getConfigFile $DROPBEAR_PARAMS_2

      if [ ! -f "$DROPBEAR_PARAMS_2" ]; then
        echo "Dropbear param 2: $DROPBEAR_PARAMS_2 generation failure"
        exit 127
      fi
fi
WAREHOUSE_ENV="$RAMDISK_PATH/warehouse_mode_active"
PID_FILE="/run/start_ssh.pid"
if ! mkdir -p /run 2>/dev/null; then
    echo "Failed to create /run directory"
    exit 1
fi
if [ -f "$PID_FILE" ]; then
    if read -r _pid < "$PID_FILE" 2>/dev/null && [ -n "$_pid" ] && [ -d "/proc/$_pid" ]; then
        echo "An instance of start_ssh.sh is already running !!! Exiting !!!"
        exit 0
    fi
fi
rm -f "$PID_FILE"
if ! ( umask 077; set -C; : > "$PID_FILE" ) 2>/dev/null || [ ! -O "$PID_FILE" ] || [ -L "$PID_FILE" ]; then
    echo "Failed to create PID file securely"
    exit 1
fi
echo $$ > "$PID_FILE"
trap 'rm -f "$PID_FILE"' EXIT

# Accepts only dotted-quad addresses; rejects 0.x.x.x (includes 0.0.0.0, which
# would make dropbear listen on every interface) and ambiguous leading zeros
is_ipv4()
{
    case "$1" in
        ''|*[!0-9.]*|.*|*.|*..*) return 1 ;;
    esac
    _oldifs=$IFS
    IFS=.
    set -- $1
    IFS=$_oldifs
    [ $# -eq 4 ] || return 1
    _first=1
    for _o in "$@"; do
        case "$_o" in
            ????*|0?*) return 1 ;;
        esac
        [ "$_o" -le 255 ] || return 1
        if [ $_first -eq 1 ]; then
            [ "$_o" -ne 0 ] || return 1
            _first=0
        fi
    done
    return 0
}

# Rejects the unspecified address in any spelling (::, 0::0, 0:0:0:0:0:0:0:0)
is_ipv6()
{
    case "$1" in
        ''|*[!0-9A-Fa-f:]*|*:::*) return 1 ;;
        *:*) ;;
        *) return 1 ;;
    esac
    _oldifs=$IFS
    IFS=:
    set -- $1
    IFS=$_oldifs
    [ $# -le 9 ] || return 1
    _nonzero=0
    for _g in "$@"; do
        case "$_g" in
            ?????*) return 1 ;;
            *[1-9A-Fa-f]*) _nonzero=1 ;;
        esac
    done
    [ $_nonzero -eq 1 ]
}

ipAddress=""
addrRejected=0
checkForInterface()
{
   interface=$1
   # Callers use these variables; never let unvalidated file content leak out
   ipv6address=""
   ipv4address=""
   if [ -f /tmp/.ipv6$interface ]; then
       # read returns failure at EOF without a trailing newline but still sets the variable
       if { read -r ipv6address < "/tmp/.ipv6$interface" || [ -n "$ipv6address" ]; } 2>/dev/null && is_ipv6 "$ipv6address"; then
           echo "Reading IPv6 address for $interface"
       else
           echo "Rejecting invalid IPv6 address for $interface: $ipv6address"
           ipv6address=""
           addrRejected=1
       fi
   fi
   if [ -f /tmp/.ipv4$interface ]; then
       if { read -r ipv4address < "/tmp/.ipv4$interface" || [ -n "$ipv4address" ]; } 2>/dev/null && is_ipv4 "$ipv4address"; then
           echo "Reading IPv4 address for $interface"
       else
           echo "Rejecting invalid IPv4 address for $interface: $ipv4address"
           ipv4address=""
           addrRejected=1
       fi
   fi
}

USE_DEVKEYS="-f authorized_keys_dev"
# tr181 -g returns the value on stderr, so stderr must be captured
DEVICETYPE=$(tr181 -g Device.DeviceInfo.X_RDKCENTRAL-COM_RFC.Identity.DeviceType 2>&1)
if [ "$BUILD_TYPE" = "prod" ]; then
    USE_DEVKEYS=""
elif [ "$DEVICETYPE" = "PROD" ]; then
    USE_DEVKEYS=""
fi

/bin/systemctl set-environment USE_DEVKEYS="$USE_DEVKEYS"

#RFC check for MOCA SSH enable/not.
isMOCASSHEnable=$(/usr/bin/tr181Set -d  Device.DeviceInfo.X_RDKCENTRAL-COM_RFC.Feature.MOCASSH.Enable 2>&1 > /dev/null)

echo "RFC_ENABLE_MOCASSH:$isMOCASSHEnable"

if [ "$COMMUNITY_BUILDS" = "true" ]; then
    # Source Dropbear configuration    
    [ -f /etc/default/dropbear ] && . /etc/default/dropbear

    if [ -z "${DROPBEAR_RSAKEY_DIR}" ]; then
        echo "DROPBEAR_RSAKEY_DIR is not set"
        exit 1
    elif [ ! -f "${DROPBEAR_RSAKEY_DIR}/dropbear_rsa_host_key" ]; then
        systemctl start dropbearkey.service
    fi

    DROPBEAR_PARAMS="${DROPBEAR_RSAKEY_DIR}/dropbear_rsa_host_key"
fi
loop=1
address=""
# mediaclient code
if [ "$DEVICE_TYPE" = "mediaclient" ]; then
      while [ $loop -eq 1 ]
      do
           if [ "$WIFI_INTERFACE" ] && [ ! "$ipAddress" ];then
                 checkForInterface "$WIFI_INTERFACE"
                 ipAddress="$ipAddress $ipv6address $ipv4address"
           fi
           Interface=`getMoCAInterface`
           checkForInterface "$Interface"
           ipAddress="$ipAddress $ipv6address $ipv4address"
           break

           if [ "$isMOCASSHEnable" = "true" ];then
               ipAddress="$ipAddress `ifconfig $MOCA_INTERFACE |grep 169.254.* |tr -s ' '| cut -d ' ' -f3 | sed -e 's/addr://g'`"
           fi
           sleep 5
     done

     #Concatenating all ip addresses
     IP_ADDRESS_PARAM=""
     for i in $ipAddress;
     do
          if is_ipv4 "$i" || is_ipv6 "$i"; then
              IP_ADDRESS_PARAM="$IP_ADDRESS_PARAM -p $i:22"
          fi
     done
     if [ -z "$IP_ADDRESS_PARAM" ]; then
         # An empty list would make dropbear listen on every interface
         echo "No valid IP address to bind dropbear to, not starting"
         exit 1
     fi
     if [ -e /sbin/dropbear ] || [ -e /usr/sbin/dropbear ] ; then
          if [ -f /etc/os-release ];then
                if [ "$COMMUNITY_BUILDS" = "true" ]; then
                      /bin/systemctl set-environment DROPBEAR_PARAMS="-r $DROPBEAR_PARAMS"
                else
                      /bin/systemctl set-environment DROPBEAR_PARAMS="-r $DROPBEAR_PARAMS_1 -r $DROPBEAR_PARAMS_2"
                fi
                /bin/systemctl set-environment IP_ADDRESS_PARAM="$IP_ADDRESS_PARAM"
          else
              dropbear -s -b /etc/sshbanner.txt -s -a -r $DROPBEAR_PARAMS_1 -r $DROPBEAR_PARAMS_2 $IP_ADDRESS_PARAM $USE_DEVKEYS &
          fi
     fi
     exit 0
fi

startDropbear()
{
     ipAddress=$1
     if ! is_ipv4 "$ipAddress" && ! is_ipv6 "$ipAddress"; then
         # Exit so dropbear.service (ExecStartPre) does not start with stale bind settings
         echo "Invalid IP address: $ipAddress"
         exit 1
     fi
     echo --------- $interface got an ip $ipAddress starting dropbear service ---------
     if [ -f /etc/os-release ];then
          /bin/systemctl set-environment IP_ADDRESS="$ipAddress"
          if [ "$COMMUNITY_BUILDS" = "true" ]; then
                /bin/systemctl set-environment DROPBEAR_PARAMS="-r $DROPBEAR_PARAMS"
          else
                /bin/systemctl set-environment DROPBEAR_PARAMS="-r $DROPBEAR_PARAMS_1 -r $DROPBEAR_PARAMS_2"
          fi
     else
          dropbear -b /etc/sshbanner.txt -s -a -r $DROPBEAR_PARAMS_1 -r $DROPBEAR_PARAMS_2 -p $ipAddress:22 $USE_DEVKEYS &
     fi
     echo "$ipAddress" > /tmp/.dropbearBoundIp
}

# non-mediaclient devices
while [ $loop -eq 1 ]
do
    estbIp=$(getIPAddress)
    if [ "X$estbIp" == "X" ]; then
         sleep 15
    else
         if [ "$IPV6_ENABLED" = "true" ]; then
              if [ "Y$estbIp" != "Y$DEFAULT_IP" ] && [ -f $WAREHOUSE_ENV ]; then
                   startDropbear "$estbIp"
                   loop=0
              elif [ ! -f /tmp/estb_ipv4 ] && [ ! -f /tmp/estb_ipv6 ]; then
                   sleep 15
              elif [ "Y$estbIp" == "Y$DEFAULT_IP" ] && [ -f /tmp/estb_ipv4 ]; then
                   #echo "waiting for IP ..."
                   sleep 15
              elif [ "Y$estbIp" == "Y$DEFAULT_IP" ] && [ -f /tmp/estb_ipv6 ]; then
                   #echo "waiting for IP ..."
                   sleep 15
              else
                   startDropbear "$estbIp"
                   loop=0
              fi
         else
              if [ "Y$estbIp" == "Y$DEFAULT_IP" ]; then
                   #echo "waiting for IP ..."
                   sleep 15
              else
                   startDropbear "$estbIp"
                   loop=0
              fi
         fi
    fi
done

exit 0
