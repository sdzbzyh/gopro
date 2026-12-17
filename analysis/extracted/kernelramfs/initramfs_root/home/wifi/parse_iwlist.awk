#
# wifi-select, a tool for easy wireless network connection using netcfg
#
# Project home: https://github.com/sphynx/wifi-select/
#
# Licensed under GPL v2
# (C) Ivan N. Veselov <veselov@gmail.com> aka sphynx, 2009-2012
#
BEGIN { OFS = "\t"; } # OFS is a field separator used for "print"
/\<Cell/ {
    # New cell description has started, so we need to print a previous one.
    # Detect security mode first.
    if (wpa || wpa2) { 
        #print "wpa|| wpa2"
	if (wpa) { security = security"["ie"-"Auth_wpa"-"Pair_wpa"]"; }
	if (wpa2) { security = security"["ie2"-"Auth_wpa2"-"Pair_wpa2"]"; }
    } else { 
        if (wep) { security = "[WEP]" } else { security = "[NONE]" }
    }
    if (essid) print address, freq*1000, quality, security, "\""essid"\"";
    # Reset security flags.
    wep = 0; flag = 0; security = "";tmp = ""; quality = ""; freq  = "";
    wpa = 0; Auth_wpa = ""; wpa2 = 0; Auth_wpa2 = "";
    Pair_wpa = ""; Pair_wpa2 = "";
} 
/Address:/ {
    #address = substr($0,30);
    address = $5;
}
/\<ESSID:/ {
    essid = substr($0, index($0, ":") + 1);
    essid = substr(essid, 2, length(essid) - 2)  # discard quotes
}
/Signal level=/ {
    tmp=substr($0,match($0,"Signal level=")+13);
    split(tmp,level,"/");
    quality=level[1];
}
/\<Frequency:/{
    tmp=split($1,level,":");
    freq=level[2];
}
/\<Encryption key:(o|O)n/ { wep = 1 }
/\<IE:.*WPA\ .*/ { 
    ie = substr($2,match($2,"WPA"));
    wpa = 1 
    flag = 1
    #print "ie=" ie
    }
/\<IE:.*WPA2\ .*/ { 
    ie2 = substr($3,match($3,"WPA2"));
    wpa2 = 1
    flag = 2 
    #print "ie2=" ie2
    }
/\<Authentication/ {
    if ( $3 == "(1)" ) {
	tmp=$5;
    }
    else if ( $3 == "(2)" ) {
        tmp=$5"+"$6;
    }
    else if ( $3 == "(3)" ) {
        tmp=$5"+"$6"+"$7;
    }
    if ( flag==1 ) {
        Auth_wpa=tmp;
    }
    else if (flag == 2 ) {
        Auth_wpa2=tmp;
    }
    #print "Auth_wpa=" Auth_wpa "Auth_wpa2=" Auth_wpa2
}
/\<Pairwise/ {
    if ( $3 == "(1)" ) {
	tmp=$5;
    }
    else if ( $3 == "(2)" ) {
        tmp=$5"+"$6;
    }
    else if ( $3 == "(3)" ) {
        tmp=$5"+"$6"+"$7;
    }
    if ( flag==1 ) {
        Pair_wpa = tmp;
    }
    else if (flag == 2 ) {
        Pair_wpa2 = tmp;
    }
}
END {
    # handle last cell
    if (wpa || wpa2) { 
        #print "wpa|| wpa2"
	if (wpa) { security = security"["ie"-"Auth_wpa"-"Pair_wpa"]"; }
	if (wpa2) { security = security"["ie2"-"Auth_wpa2"-"Pair_wpa2"]"; }
    } else { 
        if (wep) { security = "[WEP]" } else { security = "[NONE]" }
    }
    if (essid) print address, freq*1000, quality, security, "\""essid"\"";
}
