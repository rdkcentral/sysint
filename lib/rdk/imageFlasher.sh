#!/bin/sh
##
# If not stated otherwise in this file or this component's LICENSE file the
# following copyright and licenses apply:
#
# Copyright 2020 RDK Management
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http:##www.apache.org#licenses#LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
##
#

. /etc/include.properties
. /etc/device.properties

export PATH=$PATH:/usr/bin:/bin:/usr/local/bin:/sbin:/usr/local/lighttpd/sbin:/usr/local/sbin
export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/Qt/lib:/usr/local/lib
    
# input arguments
PROTO=$1
CLOUD_LOCATION=$2
DOWNLOAD_LOCATION=$3
UPGRADE_FILE=$4
REBOOT_FLAG=$5
PDRI_UPGRADE=$6

if [ ! $PROTO ];then echo "Missing the upgrade proto..!"; exit -2;fi
if [ ! $CLOUD_LOCATION ];then echo "Missing the cloud image location..!"; exit -2;fi
if [ ! $DOWNLOAD_LOCATION ];then echo "Missing the local download image location..!"; exit -2;fi
if [ ! $UPGRADE_FILE ];then echo "Missing the image file..!"; exit -2;fi
if [ ! $REBOOT_FLAG ] && [  "$DEVICE_TYPE" != "mediaclient" ];then echo "Missing the reboot flag..!"; exit -2;fi

LOG_FILE="$LOG_PATH/swupdate.log"
ret=1

if [ "$DEVICE_TYPE" == "mediaclient" ]; then
    if [ -f /usr/bin/FlashApp ];then
        # Flashing the image
            # Changes added by Asha # rdkcentral-sysint_Medium_053  here opt dir an example for flash src dir
            FLASH_SRC_DIR="/opt"
            case "$UPGRADE_FILE" in
                */*|.|..|"") echo "Invalid image file name"; exit -2;;
            esac
            # Changes added by Asha # rdkcentral-sysint_Low_012
            case "$DOWNLOAD_LOCATION$UPGRADE_FILE" in
                *[[:space:]]*) echo "Whitespace not allowed in image path"; exit -2;;
            esac
            DOWNLOAD_REAL=$(cd "$DOWNLOAD_LOCATION" 2>/dev/null && pwd -P)
            case "$DOWNLOAD_REAL" in
                "$FLASH_SRC_DIR"|"$FLASH_SRC_DIR"/*) ;;
                *) echo "Image location not allowed: $DOWNLOAD_LOCATION"; exit -2;;
            esac
            IMAGE_PATH="$DOWNLOAD_REAL/$UPGRADE_FILE"
            if [ ! -f "$IMAGE_PATH" ] || [ -L "$IMAGE_PATH" ] || [ "$(stat -c %u "$IMAGE_PATH")" != "0" ]; then
                echo "Image file not trusted: $IMAGE_PATH"; exit -2
            fi
            echo "/usr/bin/FlashApp $DOWNLOAD_REAL $UPGRADE_FILE"
            /usr/bin/FlashApp "$DOWNLOAD_REAL" "$UPGRADE_FILE"
            ret=$?
    else
        echo "FlashApp Utility is missing"
        ret=1
    fi
    exit $ret
fi
