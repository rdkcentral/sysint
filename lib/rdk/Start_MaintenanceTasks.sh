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

##################################################################
## Script to Start Maintenance Tasks (RFC, SWUpdate, LogUpload).
##################################################################

# Sourcing
. /etc/include.properties
. /etc/device.properties
. /lib/rdk/utils.sh

# RDK Paths
if [ -z $RDK_PATH ]; then
    RDK_PATH="/lib/rdk"
fi
if [ -z "$LOG_PATH" ]; then
    LOG_PATH="/opt/logs"
fi
COMMON_BIN_LOCATION="/usr/bin"

# IARM Events
eventSender() {
    if [ -f $COMMON_BIN_LOCATION/IARM_event_sender ]; then
        "$COMMON_BIN_LOCATION/IARM_event_sender" "$1" "$2"
    fi
}

export PATH=$PATH:/usr/bin:/bin:/usr/local/bin:/sbin:/usr/local/lighttpd/sbin:/usr/local/sbin
export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/Qt/lib:/usr/local/lib

# Maintenance RFC Events
MAINT_RFC_COMPLETE=2
MAINT_RFC_ERROR=3
MAINT_RFC_INPROGRESS=14

# Maintenance SWUpdate Events
MAINT_FWDOWNLOAD_COMPLETE=8
MAINT_FWDOWNLOAD_ERROR=9
MAINT_FWDOWNLOAD_INPROGRESS=15

# Maintenance LogUpload Events
MAINT_LOGUPLOAD_COMPLETE=4
MAINT_LOGUPLOAD_ERROR=5
MAINT_LOGUPLOAD_INPROGRESS=16

# Log files
RFC_LOG_FILE="$LOG_PATH/rfcscript.log"
LOGUPLOAD_LOG_FILE="$LOG_PATH/dcmscript.log"
SWUPDATE_LOG_FILE="$LOG_PATH/swupdate.log"

# Task binaries/ scripts
RFC_BIN="$COMMON_BIN_LOCATION/rfcMgr"
SWUPDATE_BIN="$COMMON_BIN_LOCATION/rdkvfwupgrader"
LOG_UPLOAD_BIN_PATH="/usr/bin/logupload"

# Log Functions
rfcLog ()
{
    echo "`/bin/timestamp` : $0: $*" >> $RFC_LOG_FILE
}

swupdateLog()
{
    echo "`/bin/timestamp` : $0: $*" >> $SWUPDATE_LOG_FILE
}

logUploadLog()
{
    echo "`/bin/timestamp` : $0: $*" >> $LOGUPLOAD_LOG_FILE
}

# Utility Function
runMaintenanceRFCTask()
{
    if [ -f "$RFC_BIN" ]; then
        rfcLog "Starting rfcMgr Binary"
        "$RFC_BIN" >> "$RFC_LOG_FILE"
        result=$?
    else
        rfcLog "No RFC Bin/ Script"
        result=-1
    fi
    # Handle both success (0) and acceptable warning (1) exit codes, flag other results as errors
    if [ "$result" -ne 0 ] && [ "$result" -ne 1 ]; then
        eventSender "MaintenanceMGR" "$MAINT_RFC_ERROR"
    fi
}

runMaintenanceSWUpdateTask()
{
    if [ -f "$SWUPDATE_BIN" ]; then
        swupdateLog "Starting software update"
        ' "$SWUPDATE_BIN" 0 1 >> "$SWUPDATE_LOG_FILE" 2>&1 &
        sleep 1
        cdlpid=$(pidof rdkvfwupgrader)
        wait $cdlpid
        result=$?
        if [ "$result" -eq 1 ]; then
            result=-1
        else
            result=1
        fi
    else
        swupdateLog "SWUPDATE binary not found"
        result=-1
    fi
    # Handle both success (0) and acceptable warning (1) exit codes, flag other results as errors
    if [ "$result" -ne 0 ] && [ "$result" -ne 1 ]; then '
        eventSender "MaintenanceMGR" "$MAINT_FWDOWNLOAD_ERROR"
    #fi
}

runMaintenanceLogUploadTask()
{
    # On Demand Log Upload and other initializations
    ON_DEMAND_LOG_UPLOAD=5
    TriggerType=$2 # Marked OnDemand LogUpload for second arg
    tftp_server=$LOG_SERVER # from dcm.properties
    
    if [ "$BUILD_TYPE" != "prod" ] && [ -f /opt/dcm.properties ]; then
          . /opt/dcm.properties
    else
          . /etc/dcm.properties
    fi
    
    if [ -f "$LOG_UPLOAD_BIN_PATH" ]; then
        logUploadLog "Starting log upload"
        
        if [ -L "/tmp/DCMSettings.conf" ]; then
            logUploadLog "ERROR: DCMSettings.conf is a symlink"
        else
            upload_protocol=$(grep 'LogUploadSettings:UploadRepository:uploadProtocol' /tmp/DCMSettings.conf | cut -d '=' -f2 | sed 's/^"//; s/"$//')
            [ -z "$upload_protocol" ] && upload_protocol='HTTPS'
            logUploadLog "upload_protocol: $upload_protocol"

            httplink=$(grep 'LogUploadSettings:UploadRepository:URL' /tmp/DCMSettings.conf | cut -d '=' -f2 | sed 's/^"//; s/"$//')
            if [ -n "$httplink" ]; then
                if echo "$httplink" | grep -qE '^https?://'; then
                    upload_httplink="$httplink"
                else
                    logUploadLog "ERROR: Invalid URL format in DCMSettings.conf"
                fi
            else
                logUploadLog "'LogUploadSettings:UploadRepository:URL' is not found in DCMSettings.conf"
            fi
        fi

        if [ "$BUILD_TYPE" != "prod" ] && [ -f /opt/dcm.properties ]; then
            logUploadLog "opt override is present. Ignore settings from Bootstrap config"
        else
            logUploadEndpointUrl=$(tr181 -g Device.DeviceInfo.X_RDKCENTRAL-COM_RFC.Feature.LogUploadEndpoint.URL 2>/dev/null)
            [ -n "$logUploadEndpointUrl" ] && upload_httplink="$logUploadEndpointUrl"
        fi
        logUploadLog "upload_httplink: $upload_httplink"

        uploadOnReboot=0
        uploadCheck=$(grep 'urn:settings:LogUploadSettings:UploadOnReboot' /tmp/DCMSettings.conf | cut -d '=' -f2 | sed 's/^"//; s/"$//')
        if [ "$uploadCheck" = "true" ]; then
            logUploadLog "The value of 'UploadOnReboot' is 'true', executing logupload binary"
            uploadOnReboot=1
        elif [ "$uploadCheck" = "false" ]; then
            logUploadLog "The value of 'UploadOnReboot' is 'false', executing logupload binary"
        else
            logUploadLog "Nothing to do here for uploadCheck value = $uploadCheck"
        fi

        if [ -n "$TriggerType" ] && [ "$TriggerType" -eq "$ON_DEMAND_LOG_UPLOAD" ]; then
            logUploadLog "Application triggered on demand log upload"
            logUploadLog "Executing logupload binary: $LOG_UPLOAD_BIN_PATH"
            "$LOG_UPLOAD_BIN_PATH" "$tftp_server" 1 1 "$uploadOnReboot" "$upload_protocol" "$upload_httplink" "ondemand" >> /opt/logs/dcmscript.log
            result=$?
        else
            logUploadLog "Log upload triggered from regular execution"
            logUploadLog "Executing logupload binary: $LOG_UPLOAD_BIN_PATH"
            nice -n 19 "$LOG_UPLOAD_BIN_PATH" "$tftp_server" 1 1 "$uploadOnReboot" "$upload_protocol" "$upload_httplink" >> /opt/logs/dcmscript.log &
            bg_pid=$!
            wait $bg_pid
            result=$?
        fi
    else
        logUploadLog "LOGUPLOAD binary not found"
        result=-1
    fi

    # Handle both success (0) and acceptable warning (1) exit codes, flag other results as errors
    if [ "$result" -ne 0 ] && [ "$result" -ne 1 ]; then
        eventSender "MaintenanceMGR" "$MAINT_LOGUPLOAD_ERROR"
    fi
}

################
# Main App
################
case "$1" in
    "RFC")
        # RFC Task
        runMaintenanceRFCTask
        rfcLog "RFC Task execution done"
        ;;
    "SWUPDATE")
        # Handle SWUPDATE Task
        runMaintenanceSWUpdateTask
        swupdateLog "SWUpdate Task execution done"
        ;;
    "LOGUPLOAD")
        # Handle LOGUPLOAD Task
        runMaintenanceLogUploadTask
        logUploadLog "Log Upload Task execution done"
        ;;
    *)
        # Handle invalid arguments
        echo "Invalid Task: $1"
        echo "Usage: $0 [RFC|SWUPDATE|LOGUPLOAD [TRIGGER_TYPE]]"
        exit 2
        ;;
esac

