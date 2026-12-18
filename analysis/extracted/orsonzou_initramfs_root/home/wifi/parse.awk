#!/bin/sh
#****************************************************************************

#  Copyright(c) 2014 by Morega Systems Inc. ALL RIGHTS RESERVED.

#  This Information is proprietary to Morega Systems Inc., Toronto, Ontario
#  (Morega) and MAY NOT be copied by any method or incorporated into
#  another program without the express written consent of Morega. This
#  Information or any portion thereof remains the property of Morega. The
#  Information contained herein is believed to be accurate and Morega
#  assumes no responsibility or liability for its use in any way and conveys
#  no license or title under any patent or copyright and makes no
#  representation or warranty that this Information is free from patent or
#  copyright infringement.

#****************************************************************************

BEGIN { OFS = "\t"; } # OFS is a field separator used for "print"
/^BSS/ {
    # New cell description has started, so we need to print a previous one.
    # Detect security mode first.
    if (wpa || rsn) { 
        #print "wpa|| rsn"
	if (wpa) { security = security"[WPA-"Auth_wpa"-"Pair_wpa"]"; }
	if (rsn) { security = security"[WPA2-"Auth_rsn"-"Pair_rsn"]"; }
    } else { 
        if (wep) { security = "[WEP]" } else { security = "[NONE]" }
    }
    if (wps) {
	security = security"[WPS]"
    }
    if (ess) {
	security = security"[ESS]"
    }
    if (essid) print address, freq, quality, security, essid;
    # Reset security flags.
    wep = 0; security = ""; quality = ""; freq  = "";
    wpa = 0; rsn = 0; ess = 0; wps = 0;
    Auth_wpa = ""; Auth_rsn = ""; Pair_wpa = ""; Pair_rsn = "";
} 
/^BSS/ {
    address = substr($2,1,17);;
}
/\<SSID:/ {
    essid=substr($0,8);
    essid="\""essid"\""
}
/\<signal:/ {
    split($2,level,".");
    quality=level[1];
}
/\<freq:/{
    freq=$2
}
/\<capability:/ && /Privacy/  { wep = 1 }
/\<capability:/ && /ESS/  { ess = 1 }
/\<WPA/ {
    if (wep) { wpa = 1 }
    }
/\<WPS:/ {
    if (wep) { wps = 1 }
}
/\<RSN:/ {
    if (wep) { rsn = 1 }
    }
/\*\ Pairwise\ ciphers:/ {
    if (wpa) {
	if ( $5 == "" ) { Pair_wpa = $4; }
	else { Pair_wpa = $4"+"$5; }
    }
    if (rsn) {
	if ( $5 == "" ) { Pair_rsn = $4; }
	else {  Pair_rsn = $4"+"$5; }
    }
}
/\*\ Authentication\ suites:/ {
    if (wpa) { Auth_wpa = $4; }
    if (rsn) { Auth_rsn = $4; }
}

END {
    # handle last cell
    if (wpa || rsn) { 
        #print "wpa|| rsn"
	if (wpa) { security = security"[WPA-"Auth_wpa"-"Pair_wpa"]"; }
	if (rsn) { security = security"[WPA2-"Auth_rsn"-"Pair_rsn"]"; }
    } else { 
        if (wep) { security = "[WEP]" } else { security = "[NONE]" }
    }
    if (wps) {
	security = security"[WPS]"
    }
    if (ess) {
	security = security"[ESS]"
    }
    if (essid) print address, freq, quality, security, essid;
}
