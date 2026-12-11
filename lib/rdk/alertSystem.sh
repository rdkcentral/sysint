#!/bin/sh
##############################################################################
# If not stated otherwise in this file or this component's LICENSE file the
# following copyright and licenses apply:
#
# Copyright 2026 RDK Management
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

# Purpose: This script is used to backup the Logs
# Scope: RDK devices
# Usage: This script is triggered by systemd service 
##############################################################################


SCRIPT_NAME=`basename "$0"`

# Arguments count check
if [ "$#" -ne 2 ]; then
  echo "**************************************************"
  echo "Usage: $SCRIPT_NAME <Process Name> <Alert Message>"
  echo "**************************************************"
  exit 1
fi

# Argument Assigment
MSG_DATA="$2"
PROCESS_NAME="$1"

# Setup the config File
if [ -f /etc/device.properties ];then
     . /etc/device.properties
fi

# Utility script for getting MAC address utilities
if [ -f /lib/rdk/utils.sh ];then
     . /lib/rdk/utils.sh
fi

if [ -f /lib/rdk/getPartnerId.sh ];then 
    . /lib/rdk/getPartnerId.sh
fi

if [ -f $RDK_PATH/exec_curl_mtls.sh ]; then
    . $RDK_PATH/exec_curl_mtls.sh
else 
    echo "$SCRIPT_NAME: exec_curl_mtls.sh not found, exiting!"
    exit 1
fi

# Configuration Files
VERSION=1
EXECUTION_ID="$$"
HTTP_CODE="/tmp/alertSystemHttpCode_${EXECUTION_ID}"
HTTP_FILENAME="/tmp/alertSystemHttpResponse_${EXECUTION_ID}.txt"

# File that is made available via DCM after processing the DCA profile by T2
TELEMETRY_PROFILE_DEFAULT_PATH="/tmp/DCMSettings.conf"

EnableOCSPStapling="/tmp/.EnableOCSPStapling"
EnableOCSP="/tmp/.EnableOCSPCA"

currentTime=`date '+%Y-%m-%d %H:%M:%S'`
partnerId=$(getPartnerId)
echo "$SCRIPT_NAME: $currentTime"

# Loggging should be handled by the caller 
alertLog() {
    echo "`/bin/timestamp` : $0: $*" 
}

# Extract upload end point from DCM processed telemetry profile
if [ -f "$TELEMETRY_PROFILE_DEFAULT_PATH" ] && [ ! -L "$TELEMETRY_PROFILE_DEFAULT_PATH" ]; then
    DCM_SETTINGS_OWNER=$(stat -c '%u' "$TELEMETRY_PROFILE_DEFAULT_PATH" 2>/dev/null)
    if [ "$DCM_SETTINGS_OWNER" = "0" ]; then
        UPLOAD_END_POINT=`grep '"uploadRepository:URL":"' "$TELEMETRY_PROFILE_DEFAULT_PATH" | awk -F 'uploadRepository:URL":' '{print $NF}' | awk -F '",' '{print $1}' | sed 's/"//g' | sed 's/}//g'`
        if [ -z "$UPLOAD_END_POINT" ]; then
            alertLog "Empty upload endpoint: $UPLOAD_END_POINT from $TELEMETRY_PROFILE_DEFAULT_PATH"
            exit 1
        fi
             if [ "$(printf '%s\n' "$UPLOAD_END_POINT" | wc -l)" -ne 1 ] || ! printf '%s\n' "$UPLOAD_END_POINT" | grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~%/&=+-]*)?(\?[A-Za-z0-9._~%/&=+-]*)?$'; then

            alertLog "Invalid upload endpoint in $TELEMETRY_PROFILE_DEFAULT_PATH"
            exit 1
        fi
        alertLog "Deep sleep notification end point = $UPLOAD_END_POINT"
    else
        alertLog "$TELEMETRY_PROFILE_DEFAULT_PATH is not owned by root"
        exit 1
    fi
else
    alertLog "$TELEMETRY_PROFILE_DEFAULT_PATH, File Not Found"
    exit 1
fi

# Device attributes
estb_mac=$(getEstbMacAddress)
software_version=`grep ^imagename: /version.txt | cut -d ':' -f2`


HTTP_DATA_FILENAME=$(mktemp /tmp/alertSystemData.XXXXXX 2>/dev/null)
if [ -z "$HTTP_DATA_FILENAME" ]; then
    alertLog "$SCRIPT_NAME: unable to create HTTP data file"
    exit 1
fi
chmod 600 "$HTTP_DATA_FILENAME" 2>/dev/null
trap 'rm -f "$HTTP_DATA_FILENAME"' EXIT

jsonEscape() {
    printf '%s' "$1" | tr '\001-\037' ' ' | sed 's/\\/\\\\/g; s/"/\\"/g'
}

MSG_DATA_JSON=$(jsonEscape "$MSG_DATA")
PROCESS_NAME_JSON=$(jsonEscape "$PROCESS_NAME")
ESTB_MAC_JSON=$(jsonEscape "$estb_mac")
SOFTWARE_VERSION_JSON=$(jsonEscape "$software_version")
PARTNER_ID_JSON=$(jsonEscape "$partnerId")
CURRENT_TIME_JSON=$(jsonEscape "$currentTime")

if [ "x$PROCESS_NAME" == "xdeepSleepMgrMain" ]; then
    # Message data is actual metadata header in case of trigger from deepSleep manager process
    strjson="{\"searchResult\":[{\"Time\":\"$CURRENT_TIME_JSON\"},{\"process_name\":\"$PROCESS_NAME_JSON\"},{\"mac\":\"$ESTB_MAC_JSON\"},{\"Version\":\"$SOFTWARE_VERSION_JSON\"},{\"PartnerId\":\"$PARTNER_ID_JSON\"},{\"$MSG_DATA_JSON\":\"1\"}]}"
else
    strjson="{\"searchResult\":[{\"process_name\":\"$PROCESS_NAME_JSON\"},{\"mac\":\"$ESTB_MAC_JSON\"},{\"Version\":\"$SOFTWARE_VERSION_JSON\"},{\"msgTime\":\"$CURRENT_TIME_JSON\"},{\"PartnerId\":\"$PARTNER_ID_JSON\"},{\"logEntry\":\"$MSG_DATA_JSON\"}]}"
fi

printf '%s' "$strjson" > "$HTTP_DATA_FILENAME"

if [ -f "$EnableOCSPStapling" ] || [ -f "$EnableOCSP" ]; then
    CURL_INPUT=" -w '%{http_code}\n' -H \"Accept: application/json\" -H \"Content-type: application/json\" -X POST -d \"@$HTTP_DATA_FILENAME\" -o \"$HTTP_FILENAME\" \"$UPLOAD_END_POINT\" --cert-status --connect-timeout 30 -m 30 "
else
    CURL_INPUT=" -w '%{http_code}\n' -H \"Accept: application/json\" -H \"Content-type: application/json\" -X POST -d \"@$HTTP_DATA_FILENAME\" -o \"$HTTP_FILENAME\" \"$UPLOAD_END_POINT\" --connect-timeout 30 -m 30 "
fi
alertLog "$SCRIPT_NAME: CURL_INPUT : $CURL_INPUT"

## Execute curl command with mTLS
response=`exec_curl_mtls "$CURL_INPUT" "alertLog"`
TLSRet=$?
## - Do not introduce any other logging in between collecting return status

alertLog "Response from exec_curl_mtls: $response"
http_code=$(awk -F\" '{print $1}' $HTTP_CODE)
alertLog "$SCRIPT_NAME: Return Status: $TLSRet, HTTP CODE:$http_code"
if [ "$TLSRet" = "0" ] && [ "$http_code" = "200" ]; then
    #Upload success
    rm -f $HTTP_FILENAME $HTTP_CODE
    exit 0
else
    #Upload failed
    rm -f $HTTP_FILENAME $HTTP_CODE
    exit 1
fi
