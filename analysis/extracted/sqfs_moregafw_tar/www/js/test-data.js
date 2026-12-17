//////////////////////////////////////////////////////////////
// declare test data model
//


'use strict';

function createTestDataModel(app) {
    app.service('testDataModel', function testDataModel() {
        this.goodStaus = {
            status: {
                code: '0'
            }
        };

        this.firmwareInfoResponse = {
            "general":
            {
                "firmware": "1.2.p3",
                "datetime": "Mon May 26 13:35:20 EDT 2014",
                "serial_number": "00000012345"
            }
        };

        this.deviceInfoResponse = {
            "device":
            {
                "name": "Supertubes 01"
            }
        };

        this.networkInfoResponse = {
            "network":
            {
                "static": "false",
                "address": "192.168.1.2",
                "netmask": "255.255.255.0",
                "gateway": "192.168.1.1",
                "mac": "f0:de:f1:d3:7d:e4"
            }
        };

        this.wirelessInfoResponse = {
            "wireless":
            {
                "status":
                {
                    "radio": "on"
                },
                "ssids_in_range":
                [
                {
                    "ssid": "MSI-Corporate",
                    "password_required": "yes"
                },
                {
                    "ssid": "\"MSI-Guest\"",
                    "password_required": "no"
                }
                ],
                "cached_ssids":
                [
                {
                    "ssid": "\"SSID1\"",
                    "password": "password1"
                },
                {
                    "ssid": "SSID2",
                    "password": ""
                }
                ]
            }
        };

        this.diskInfoResponse = {
            "disks":
            [
            {
                "id": "1f13b41c-3003-4bf3-a67c-cbc1d73910c4",
                "filesystem": "/dev/sda1",
                "mount_point": "/",
                "is_internal": true,
                "fs_type": "ext4",
                "total_space": 243707568128,
                "free_space": 29009510400
            },
            {
                "id": "ACCB-102C",
                "filesystem": "/dev/sdb1",
                "mount_point": "/media/A-DATA_UFD",
                "is_internal": false,
                "fs_type": "vfat",
                "total_space": 3968413696,
                "free_space": 1689292800
            }
            ]
        };

        this.externalDiskInfoResponse = {
            "disks":
            [
            {
                "device_path": "/dev/sda",
                "uuid": "8e34d68832534715b0eeeff586300f08925f582d",
                "port": "ATA1",
                "model_name": "WDC WD5000LPVX-2",
                "manufacturer_name": "ATA     ",
                "serial_number": "",
                "total_capacity": "500107862016",
                "connection_type": "fixed",
                "storage_type" : "internal",
                "partitions":
                [
                   {
                       "id": "6a46438e-32fd-4fb4-bf53-0d9836a898dd",
                       "filesystem": "/dev/sda1",
                       "mount_point": "/mnt/exttmpfs/media/contents",
                       "total_space": "457915616",
                       "free_space": "433818860"
                   }
                ]
            },
            {
                "device_path": "/dev/sdb",
                "uuid": "439c722780c432c0ef7c9177a80ff65be4cc25f2",
                "port": "USB3",
                "model_name": "Flash Disk",
                "manufacturer_name": "USB",
                "serial_number": "FBD1109160702110",
                "total_capacity": "1002438656",
                "connection_type": "removable",
                "storage_type" : "sync",
                "partitions":
                [
                    {
                        "id": "943E-46B4",
                        "filesystem": "/dev/sdb1",
                        "mount_point": "/mnt/exttmpfs/media/sdb1-USB_DISK",
                        "total_space": "0",
                        "free_space": "0"
                    }
                ]
            }
            ]
        };

        this.jakartaUrlResponse = {
            "jakarta":
            {
                "url": "http://localhost:1234/"
            }
        };

        this.jakartaSecurityResponse = {
            "jakarta_security":
            {
                "client_id": "1234",
                "client_secret": "5678",
                "username": "test@gopro.com",
                "password": "password_for_username",
                "user_agent": "gpsdk_jakarta ; Device=Supertubes",
                "server_scope": "public me upload"
            }
        };

        this.authenticationInfoResponse = {
            "authentication_info":
            {
                "method":"password_flow",
                "username":"st_dev2@gopro.com",
                "user_id":"d39ce150-7dde-43ae-945b-72ab56122a44"
            }
        };

        this.wirelessConnectionOkResponse = {
            "status":
            {
                "code": "0",
                "message": "Connect to XXXX OK."
            }
        };

        this.wirelessPasswordErrorResponse = {
            "status":
            {
                "code": "65535",
                "message": "Failed to establish connection with ssid 'XXXX': Fail [1]:Connection Error."
            }
        };

        this.dlnaFeaturesResponse = {
            "dlna":
            {
                "status": "on"
            }
        };

        this.fileShareResponse = {
            "file_share":
            {
                "status": "off"
            }
        };

        this.deleteOriginalResponse = {
            "delete_original":
            {
                "status": "off"
            }
        };

        this.autoNsUpdateResponse = {
            "auto_ns_fw_update":
            {
                "status": "on"
            }
        };

        this.uploadOriginalResponse = {
            "upload_original":
            {
                "status": "on"
            }
        };

        this.transcodingParametersResponse = {
            "transcoding":
            {
                "resolution_x": "848",
                "resolution_y": "480",
                "bitrate": "1200000",
                "framerate": "30"
            }
        };

        this.streamingParametersResponse = {
            "streaming":
            {
                "current_resolution":
                {
                    "horizontal": "848",
                    "vertical": "480"
                },
                "available_resolutions":
                [
                "HD720p",
                "FULL_HD",
                "848x480"
                ]
            }
        };

        this.contentItemsResponse = {

            "jpeg_base_uri" : "/media/getJpeg/",
            "jpeg_sequence_base_uri" : "/media/getJpegSequence/",
            "video_base_uri" : "/media/getVideo/",
            "thumbnail_base_uri" : "/media/getThumbnail/",

            "content_items" : [
                {
                    "gumi" : "pDCIMp140GOPROpGOPR0001eMP4-34-55462703",
                    "type" : "mp4",
                    "filename" : "GOPRO001.mp4",
                    "medium_id" : "459476211055600573",
                    "meta_info" :
                    { 
                        "date_captured" : "2012-04-23T18:25:43.511Z", 
                        "duration" : "270",
                        "hero_moments" : "",
                        "favorites" : "false" 
                    },
                    "available_proxies" :
                    [
                        {
                        "width" : "854",
                        "height" : "480",
                        "framerate" : "30",
                        "bitrate" : "800"
                        },
                        {
                        "width" : "1280",
                        "height" : "720",
                        "framerate" : "30",
                        "bitrate" : "1200"
                        }
                    ]
                },
                {
                    "gumi" : "pDCIMp140GOPROpGOPR0001eJPG-5462703",
                    "type" : "jpeg",
                    "filename" : "GOPRO001.jpg",
                    "medium_id" : "105560057345947621",
                    "meta_info" :
                    { 
                        "date_captured" : "2014-03-23T18:47:43.511Z", 
                        "hero_moments" : "",
                        "favorites" : "false" 
                    }
                }
            ]
        };
            
        this.diskSmartInfoResponse = function () {/*
        === START OF INFORMATION SECTION ===
        Device Model: ADATA SX900
        Serial Number: 02723202000400000652
        LU WWN Device Id: 0 000000 000000000
        Firmware Version: 5.0.2a
        User Capacity: 256,060,514,304 bytes [256 GB]
        Sector Size: 512 bytes logical/physical
        Device is: Not in smartctl database [for details use: -P showall]
        ATA Version is: 8
        ATA Standard is: ACS-2 revision 3
        Local Time is: Fri May 30 10:49:58 2014 EDT
        SMART support is: Available - device has SMART capability.
        SMART support is: Enabled
        === START OF READ SMART DATA SECTION ===
        SMART overall-health self-assessment test result: PASSED
        General SMART Values:
            Offline data collection status: (0x00) Offline data collection activity
        was never started.
        Auto Offline Data Collection: Disabled.
        Self-test execution status: ( 0) The previous self-test routine completed
        without error or no self-test has ever
        been run.
        Total time to complete Offline
        data collection: ( 0) seconds.
        Offline data collection
        capabilities: (0x7b) SMART execute Offline immediate.
        Auto Offline data collection on/off support.
        Suspend Offline collection upon new
        command.
        Offline surface scan supported.
        Self-test supported.
        Conveyance Self-test supported.
        Selective Self-test supported.
        SMART capabilities: (0x0003) Saves SMART data before entering
        power-saving mode.
        Supports SMART auto save timer.
        Error logging capability: (0x01) Error logging supported.
        General Purpose Logging supported.
        Short self-test routine
        recommended polling time: ( 1) minutes.
        Extended self-test routine
        recommended polling time: ( 48) minutes.
        Conveyance self-test routine
        recommended polling time: ( 2) minutes.
        SCT capabilities: (0x0021) SCT Status supported.
        SCT Data Table supported.
        SMART Attributes Data Structure revision number: 10
        Vendor Specific SMART Attributes with Thresholds:
            ID# ATTRIBUTE_NAME FLAG VALUE WORST THRESH TYPE UPDATED WHEN_FAILED RAW_VALUE
        1 Raw_Read_Error_Rate 0x000f 110 110 050 Pre-fail Always - 39689059
        5 Reallocated_Sector_Ct 0x0033 100 100 003 Pre-fail Always - 0
        9 Power_On_Hours 0x0032 000 000 000 Old_age Always - 82652350654603
        12 Power_Cycle_Count 0x0032 100 100 000 Old_age Always - 138
        171 Unknown_Attribute 0x0032 000 000 000 Old_age Always - 0
        172 Unknown_Attribute 0x0032 000 000 000 Old_age Always - 0
        174 Unknown_Attribute 0x0030 000 000 000 Old_age Offline - 14
        177 Wear_Leveling_Count 0x0000 000 000 000 Old_age Offline - 2
        181 Program_Fail_Cnt_Total 0x0032 000 000 000 Old_age Always - 0
        182 Erase_Fail_Count_Total 0x0032 000 000 000 Old_age Always - 0
        187 Reported_Uncorrect 0x0032 100 100 000 Old_age Always - 0
        194 Temperature_Celsius 0x0022 036 043 000 Old_age Always - 36 (Min/Max 13/43)
        195 Hardware_ECC_Recovered 0x001c 120 120 000 Old_age Offline - 39689059
        196 Reallocated_Event_Count 0x0033 100 100 003 Pre-fail Always - 0
        201 Soft_Read_Error_Rate 0x001c 120 120 000 Old_age Offline - 39689059
        204 Soft_ECC_Correction 0x001c 120 120 000 Old_age Offline - 39689059
        230 Head_Amplitude 0x0013 100 100 000 Pre-fail Always - 100
        231 Temperature_Celsius 0x0013 100 100 010 Pre-fail Always - 0
        233 Media_Wearout_Indicator 0x0000 000 000 000 Old_age Offline - 5687
        234 Unknown_Attribute 0x0032 000 000 000 Old_age Always - 5511
        241 Total_LBAs_Written 0x0032 000 000 000 Old_age Always - 5511
        242 Total_LBAs_Read 0x0032 000 000 000 Old_age Always - 2089
        SMART Error Log not supported
        SMART Self-test Log not supported
        SMART Selective self-test log data structure revision number 1
        SPAN MIN_LBA MAX_LBA CURRENT_TEST_STATUS
        1 0 0 Not_testing
        2 0 0 Not_testing
        3 0 0 Not_testing
        4 0 0 Not_testing
        5 0 0 Not_testing
        Selective self-test flags (0x0):
        After scanning selected spans, do NOT read-scan remainder of disk.
        If Selective self-test is pending on power-up, resume after 0 minute delay.
        */
        }.toString().slice(14, -3);

    });
}
