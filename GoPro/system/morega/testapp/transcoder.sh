#!/bin/sh

PROG=`basename $0`

MAX=32500
MIN=31500

TRANSCODE_FILE=`find /mnt/exttmpfs/media/ -name GOPR0088_out.avc`
if [ -z "$TRANSCODE_FILE" ];then
    echo "Can't find test file GOPR0088_out.avc "
    exit 1
fi

cp "$TRANSCODE_FILE" /morega/
sync

/morega/testapp/xct/xct -f /morega/testapp/xct/cfg/1920x1080p24/GOPR_wnc.ins

size=`du /morega/GOPR0088_result.avc | awk '{ print $1 }'`

echo
echo "Transcode output size=$size"
if [ $size -lt $MAX ] && [ $size -gt $MIN ]; then
        echo "Transcode PASS"
else
        echo "Transcode FAIL"
fi
