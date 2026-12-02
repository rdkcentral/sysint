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
TEMP_LOG_DIR="/tmp/logs"
TEMP_LOG="/tmp/logs/messages.txt"
RTL_LOG_FILE="$LOG_PATH/dcmscript.log"

prepareTempLogDir() {
    if [ -L "$TEMP_LOG_DIR" ] || [ -L "$TEMP_LOG" ]; then
        return 1
    fi

    if [ ! -d "$TEMP_LOG_DIR" ]; then
        mkdir -m 700 "$TEMP_LOG_DIR" 2>/dev/null || return 1
    fi

    TEMP_LOG_DIR_OWNER=$(stat -c '%u' "$TEMP_LOG_DIR" 2>/dev/null)
    TEMP_LOG_DIR_MODE=$(stat -c '%a' "$TEMP_LOG_DIR" 2>/dev/null)
    if [ "$TEMP_LOG_DIR_OWNER" != "0" ]; then
        return 1
    fi
    if [ "$TEMP_LOG_DIR_MODE" = "755" ]; then
        chmod 700 "$TEMP_LOG_DIR" 2>/dev/null || return 1
    elif [ "$TEMP_LOG_DIR_MODE" != "700" ]; then
        return 1
    fi

    if [ -e "$TEMP_LOG" ]; then
        TEMP_LOG_OWNER=$(stat -c '%u' "$TEMP_LOG" 2>/dev/null)
        if [ "$TEMP_LOG_OWNER" != "0" ]; then
            return 1
        fi
        chmod 600 "$TEMP_LOG" 2>/dev/null || return 1
    else
        (umask 077; : >> "$TEMP_LOG") 2>/dev/null || return 1
        chmod 600 "$TEMP_LOG" 2>/dev/null || return 1
    fi

    return 0
}

STANDBY_VALID=false
if [ -f /tmp/.standby ] && [ ! -L /tmp/.standby ]; then
    STANDBY_OWNER=$(stat -c '%u' /tmp/.standby 2>/dev/null)
    if [ "$STANDBY_OWNER" = "0" ]; then
        STANDBY_VALID=true
    fi
fi

if [ "$LIGHTSLEEP_ENABLE" == "true" ] && [ "$STANDBY_VALID" = "true" ]; then
    if prepareTempLogDir; then
        if [ -f /lib/rdk/cpu-statistics.sh ];then
            sh /lib/rdk/cpu-statistics.sh >> "$TEMP_LOG"
        fi
        if [ -f /lib/rdk/vm-statistics.sh ];then
            sh /lib/rdk/vm-statistics.sh >> "$TEMP_LOG"
        fi
        if [ -f /lib/rdk/temperature-telemetry.sh ];then
            sh /lib/rdk/temperature-telemetry.sh >> "$TEMP_LOG"
        fi
    fi
    exit 0
else
    if prepareTempLogDir && [ -f "$TEMP_LOG" ] && [ -f /etc/os-release ]; then
        cat "$TEMP_LOG" >> "$LOG_PATH/messages.txt"
        rm -f "$TEMP_LOG"
    fi
    if [ -f /lib/rdk/cpu-statistics.sh ];then
        echo "Retrieving CPU instantaneous information for telemetry support" >> $RTL_LOG_FILE
        sh /lib/rdk/cpu-statistics.sh >> $LOG_PATH/messages.txt
    fi
    if [ -f /lib/rdk/vm-statistics.sh ];then
        echo "Retrieving virtual memory information for telemetry support" >> $RTL_LOG_FILE
        sh /lib/rdk/vm-statistics.sh >> $LOG_PATH/messages.txt
    fi
    if [ -f /lib/rdk/temperature-telemetry.sh ];then
        echo "Retrieving CPU Temperature for telemetry support" >> $RTL_LOG_FILE
        sh /lib/rdk/temperature-telemetry.sh >> $LOG_PATH/messages.txt
    fi
fi
