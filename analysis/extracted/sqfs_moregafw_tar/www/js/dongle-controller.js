//////////////////////////////////////////////////////////////
// declare dongle controller
//


'use strict';

function dongleController($scope, $rootScope, $controller, $interval, $sce, $filter, dongleService, deviceDetector, usSpinnerService, ngDialog) {
    $controller('RootController', { $scope: $scope });

    $scope.contentWindowSize = 20;  // Number of items to display on "Contents" tab per page
    $scope.contentStartIndex = 0;

    $scope.firmwareInfo = {};
    $scope.deviceInfo = {};
    $scope.networkInfo = {};
    $scope.wirelessInfo = {};
    $scope.diskInfo = {};
    $scope.externalDiskInfo = {};
    $scope.fixedPartitions = [];
    $scope.dlnaFeatures = {};
    $scope.fileShare = {};
    $scope.deleteOriginal = {};
    $scope.uploadOriginal = {};
    $scope.autoNsUpdate = {};

    $scope.wirelessRadioOn = true;
    $scope.isDlnaFeaturesOn = false;
    $scope.isFileShareOn = false;
    $scope.isDeleteOriginalOn = false;
    $scope.isUploadOriginalOn = false;
    $scope.isAutoNsUpdateOn = true;

    $scope.deviceName = '';

    $scope.networkConfig = {
        isStatic: false,
        IP: '',
        netMask: '',
        gateway: ''
    };

    $scope.jakartaServer = {
        url: ''
    };
    $scope.jakartaUrl = '';

    $scope.authenticationInfo = {};
    $scope.jakartaSecurity = {};
    $scope.jakartaConfig = {
        client_id: '',
        client_secret: '',
        username: '',
        password: '',
        user_agent: '',
        server_scope: ''
    };

    $scope.transcodingParameters = {};
    $scope.transcodingConfig = {
        resolution_x: '',
        resolution_y: '',
        bitrate: '',
        framerate: ''
    };

    $scope.streamingParameters = {};

    $scope.firmwareFile = undefined;
    $scope.firmwareFilePath = '';
    $scope.canUpgradeFirmware = true;  // ($scope.os === 'windows' || $scope.os === 'mac');
    $scope.upgradePercentage = 0;

    $scope.isGettingInfo = false;
    $scope.isSettingDongle = false;

    $scope.wirelessConnection = {
        ssid: '',
        passwordRequired: false,
        password: '',
        manually: true,
        showPassword: false
    };

    $scope.downloadingUrl = '';

    // $scope.isChromecasting = false;

    $scope.isBusyOnGettingInfo = function (isBusy) {
        $scope.isGettingInfo = isBusy;
        if (isBusy) {
            usSpinnerService.spin('status-spin');
        }
        else {
            usSpinnerService.stop('status-spin');
        }
        $scope.asyncApply();
    }

    $scope.isBusyOnSettingDongle = function (isBusy) {
        $scope.isSettingDongle = isBusy;
        if (isBusy) {
            usSpinnerService.spin('admin-spin');
        }
        else {
            usSpinnerService.stop('admin-spin');
        }
    }

    $scope.dumpReceivedObject = function (obj) {
        try {
            var dumpStr = $filter('json')(obj);
            $scope.appendLog('Received response');
            $scope.appendLogOnly(dumpStr);
        }
        catch (error) {
            $scope.appendLog('Invalid response received.');
        }
    }

    $scope.getGeneralInfo = function () {
        dongleService.getGeneralInfo(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            try {
                $scope.firmwareInfo = {};
                $scope.firmwareInfo = angular.copy(info.general);
                $scope.isReloadingDone = true;
            }
            catch (error) {
                $scope.firmwareInfo = {};
            }
        });
    }

    $scope.getDeviceInfo = function () {
        dongleService.getDeviceInfo(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            try {
                $scope.deviceInfo = {};
                $scope.deviceInfo = angular.copy(info.device);
                $scope.deviceName = $scope.deviceInfo.name;
                $scope.isReloadingDone = true;
            }
            catch (error) {
                $scope.deviceInfo = {};
            }
        });
    }

    $scope.getNetworkInfo = function () {
        dongleService.getNetworkInfo(function (infoType, info) {
            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.networkInfo = {};
            $scope.networkInfo = angular.copy(info.network);

            $scope.networkConfig.isStatic = ($scope.networkInfo.static == 'true');
            $scope.networkConfig.IP = $scope.networkInfo.address;
            $scope.networkConfig.netMask = $scope.networkInfo.netmask;
            $scope.networkConfig.gateway = $scope.networkInfo.gateway;
        });
    }

    $scope.getWirelessInfo = function () {
        dongleService.getWirelessInfo(function (infoType, info) {
            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            try {
                $scope.wirelessInfo = {};
                $scope.wirelessInfo = angular.copy(info.wireless);
                $scope.wirelessRadioOn = ($scope.wirelessInfo.status.radio === 'on');
            }
            catch (error) {
                $scope.wirelessRadioOn = undefined;
            }
        });
    }

    $scope.getDlnaFeatures = function () {
        dongleService.getDlnaFeatures(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.dlnaFeatures = {};
            $scope.dlnaFeatures = angular.copy(info.dlna);
            $scope.isDlnaFeaturesOn = ($scope.dlnaFeatures.status === 'on');
            $scope.isReloadingDone = true;
        });
    }

    $scope.getFileShare = function () {
        dongleService.getFileShare(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.fileShare = {};
            $scope.fileShare = angular.copy(info.file_share);
            $scope.isFileShareOn = ($scope.fileShare.status === 'on');
            $scope.isReloadingDone = true;
        });
    }

    $scope.getDeleteOriginal = function () {
        dongleService.getDeleteOriginal(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.deleteOriginal = {};
            $scope.deleteOriginal = angular.copy(info.delete_original);
            $scope.isDeleteOriginalOn = ($scope.deleteOriginal.status === 'on');
            $scope.isReloadingDone = true;
        });
    }

    $scope.getUploadOriginal = function () {
        dongleService.getUploadOriginal(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.uploadOriginal = {};
            $scope.uploadOriginal = angular.copy(info.upload_original);
            $scope.isUploadOriginalOn = ($scope.uploadOriginal.status === 'on');
            $scope.isReloadingDone = true;
        });
    }

    $scope.findAllFixedPartitions = function () {
        var fixedDisks = _.filter($scope.externalDiskInfo, function (disk) {
            return disk.connection_type === 'fixed';
        });
        if(fixedDisks.length <= 0) {
            return;
        }

        $scope.fixedPartitions = [];
        _.each(fixedDisks, function (disk) {
            _.each(disk.partitions, function (partition) {
                $scope.fixedPartitions.push({
                    id: partition.id,
                    filesystem: partition.filesystem
                });
            });
        });
    }

    $scope.getDiskInfo = function () {
        dongleService.getDiskInfo(function (infoType, info) {
            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.diskInfo = {};
            $scope.diskInfo = angular.copy(info.disks);
        });
    }

    $scope.getExternalDiskInfo = function () {
        dongleService.getExternalDiskInfo(function (infoType, info) {
            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.externalDiskInfo = {};
            $scope.externalDiskInfo = angular.copy(info.disks);

            // $scope.findAllFixedPartitions();
        });
    }

    $scope.getDiskSmartInfo = function (id) {
        dongleService.getSmartInfo(id)
            .success(function (data, status, headers, config) {
                if (status === 200) {
                    // $scope.showTextInfo(data);
                    $rootScope.$broadcast('show-text', data);
                }
                else {
                    $scope.appendLog(data);
                }
            })
            .error(function (data, status, headers, config) {
                $scope.appendLog(data);
            });

        /*
        dongleService.getSmartInfo(id, function (infoType, info) {
            if (infoType === 'error') {
                $scope.appendLog(info);
                return;
            }

            // $scope.dumpReceivedObject(info);

            $scope.showTextInfo(info);
        });
        // */
    }

    $scope.getJakartaUrl = function () {
        dongleService.getJakartaUrl(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.jakartaServer.url = info.jakarta.url;
            $scope.jakartaUrl = $scope.jakartaServer.url;
            $scope.isReloadingDone = true;
        });
    }

    $scope.getJakartaSecurity = function () {
        dongleService.getJakartaSecurity(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);
            
            $scope.jakartaSecurity = {};
            $scope.jakartaSecurity = angular.copy(info.jakarta_security);
            $scope.jakartaConfig = angular.copy(info.jakarta_security);
            $scope.isReloadingDone = true;
        });
    }

    $scope.getLastAuthenticationInfo = function () {
        dongleService.getLastAuthenticationInfo(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);
            
            $scope.authenticationInfo = {};
            $scope.authenticationInfo = angular.copy(info.authentication_info);
            $scope.isReloadingDone = true;
        });
    }

    $scope.getJakartaSecurityAndLastAuthenticationInfo = function () {

        dongleService.getJakartaSecurity(function (infoType, info) {

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);
            
            $scope.jakartaSecurity = {};
            $scope.jakartaSecurity = angular.copy(info.jakarta_security);
            $scope.jakartaConfig = angular.copy(info.jakarta_security);
        });

        dongleService.getLastAuthenticationInfo(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);
            
            $scope.authenticationInfo = {};
            $scope.authenticationInfo = angular.copy(info.authentication_info);
            $scope.isReloadingDone = true;
        });
    }

    $scope.getTranscodingParameters = function () {
        dongleService.getTranscodingParameters(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.transcodingParameters = {};
            $scope.transcodingParameters = angular.copy(info.transcoding);
            $scope.transcodingConfig = angular.copy(info.transcoding);
            $scope.isReloadingDone = true;
        });
    }

    $scope.getStreamingParameters = function () {
        dongleService.getStreamingParameters(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.streamingParameters = {};
            $scope.streamingParameters = angular.copy(info.streaming);
            $scope.isReloadingDone = true;
        });
    }

    $scope.getAutoNsUpdate = function () {
        dongleService.getAutoNsUpdate(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.autoNsUpdate = {};
            $scope.autoNsUpdate = angular.copy(info.auto_ns_fw_update);
            $scope.isAutoNsUpdateOn = ($scope.autoNsUpdate.status === 'on');
            $scope.isReloadingDone = true;
        });
    }

    $scope.getAllInfos = function () {
        $scope.isBusyOnGettingInfo(true);
        $scope.getGeneralInfo();
        $scope.appendLog("Loading General Info done.");
        $scope.getDeviceInfo();
        $scope.appendLog("Loading Device Info done.");
        $scope.getNetworkInfo();
        $scope.appendLog("Loading Network Info done.");
        $scope.getWirelessInfo();
        $scope.appendLog("Loading Wireless Info done.");
        $scope.getDlnaFeatures();
        $scope.appendLog("Loading DLNA features done.");
        $scope.getFileShare();
        $scope.appendLog("Loading File Share done.");
        $scope.getUploadOriginal();
        $scope.appendLog("Loading Upload Original done.");
        $scope.getDeleteOriginal();
        $scope.appendLog("Loading Delete Original done.");
        // $scope.getDiskInfo();
        $scope.getExternalDiskInfo();
        $scope.appendLog("Loading Disk Info done.");
        $scope.getJakartaUrl();
        $scope.appendLog("Loading Jakarta URL done.");
        $scope.getLastAuthenticationInfo();
        $scope.appendLog("Loading last authentication done.");
        $scope.getJakartaSecurity();
        $scope.appendLog("Loading Jakarta security done.");
        $scope.getTranscodingParameters();
        $scope.appendLog("Loading Transcoding Parameters done.");
        $scope.getAutoNsUpdate();
        $scope.appendLog("Loading Auto Ns Update done.");
        $scope.getStreamingParameters();
        $scope.appendLog("Loading Streaming Parameters done.");
        $scope.isBusyOnGettingInfo(false);
    }

    $scope.contents = [];
    $scope.selectedContentId = undefined;
    $scope.contentsFilenameCountmap = new Map();

    $scope.getContents = function () {
        dongleService.getContentItems(function (infoType, info) {
            $scope.isReloadingDone = false;

            if (infoType !== 'response') {
                $scope.appendLog(info);
                return;
            }

            $scope.dumpReceivedObject(info);

            $scope.contents =  { };
            $scope.contents = angular.copy(info);
            $scope.contentsFilenameCountmap.clear();
            
            for (var i = 0; i < $scope.contents.content_items.length; ++i) {
                
                var item = $scope.contents.content_items[i];
                
                if ( isNaN($scope.contentsFilenameCountmap.get(item.filename)) ) {
                    $scope.contentsFilenameCountmap.set(item.filename,  0);
                    item.filename = item.filename;
                }
                else {
                    $scope.contentsFilenameCountmap.set(item.filename, $scope.contentsFilenameCountmap.get(item.filename) + 1);
                    item.filename = item.filename + '(' + $scope.contentsFilenameCountmap.get(item.filename) + ')';
                }
                if (item.type == 'mp4' || item.type == 'jpeg') {
                    item.imgUrl = $scope.contents.thumbnail_base_uri + '/' + item.gumi + '?size=360p';
                }
                else {
                    item.imgUrl = '';
                }
            }


            $scope.isReloadingDone = true;
        });
    }

    $scope.$on('tab changed', function (event, tabName) {
        if (tabName === 'contents') {
            if ($scope.contents['content_items'] == null) {
                $scope.getContents();
            }
        }
    });

    $scope.isReloadingDone = false;
    $scope.isReloadingFailed = false;
    $scope.showWaitAndReloadingDlg = function (callback, nRetry, postCallback) {
        $scope.isBusyOnSettingDongle(true);
        $scope.isReloadingDone = false;
        $scope.isReloadingFailed = false;
        // usSpinnerService.spin('after-action-spin');
        $rootScope.$broadcast('after-action', [$scope.isReloadingFailed, 'Please wait while the settings are being applied...']);
        /*
        var args = {
            template: 'afterActionDlg',
            scope: $scope,
            showClose: false,
            closeByEscape: false,
            closeByDocument: false
        };
        ngDialog.open(args);

        var dlgId = ngDialog.latestID;
        // */

        if (nRetry === undefined) {
            nRetry = 20;
        }

        var actionIndex = 0;
        // $scope.isBusyOnGettingInfo(true);
        var timerAction = $interval(function () {
            actionIndex++;
            if (actionIndex > 1 && $scope.isReloadingDone) {
                $interval.cancel(timerAction);
                $scope.isBusyOnSettingDongle(false);
                return;
            }
            if (actionIndex >= nRetry) {
                $interval.cancel(timerAction);
                $scope.isBusyOnSettingDongle(false);
                $scope.isReloadingFailed = true;
                // usSpinnerService.stop('after-action-spin');
                $rootScope.$broadcast('after-action', [$scope.isReloadingFailed, '']);
            }
            else {
                if (callback !== undefined) {
                    callback();
                }
                else {
                    $scope.getGeneralInfo();
                }
            }
        }
        , 3000, nRetry, true);

        var unregister = $scope.$watch('isReloadingDone', function () {
            if ($scope.isReloadingDone) {
                unregister();
                // usSpinnerService.stop('after-action-spin');
                // ngDialog.close(dlgId);
                $rootScope.$broadcast('close-after-action');

                if (postCallback !== undefined) {
                    try {
                        postCallback();
                    }
                    catch (error) {}
                }
            }
        });
    }

    $scope.actionWhenCoonectionStillAvailable = function (onAvailable, onLost) {
        $scope.isBusyOnSettingDongle(true);
        $rootScope.$broadcast('after-action', [false, 'Please wait while the settings are being applied...']);

        var maxPing = 10;
        var pingInterval = 3000;
        var actionIndex = 0;
        var timerPing = $interval(function () {
            actionIndex++;
            dongleService.pingServer()
                .success(function (data, status, headers, config) {
                    $interval.cancel(timerPing);
                    $rootScope.$broadcast('close-after-action');
                    $scope.isBusyOnSettingDongle(false);
                    onAvailable();
                    return;
                })
                .error(function (data, status, headers, config) {
                    if (actionIndex >= maxPing) {
                        $interval.cancel(timerPing);
                        $rootScope.$broadcast('close-after-action');
                        $scope.isBusyOnSettingDongle(false);
                        onLost();
                        return;
                    }
                });
        }
        , pingInterval, maxPing, true);
    }

    $scope.errorCheckingInResponse = function (commandName, infoType, output) {
        var logMsg = "Response for " + commandName + ": infoType = " + infoType + ", response data:";
        $scope.appendLog(logMsg);
        $scope.appendLog(output);
        var thereIsError = false;
        if (infoType !== 'response') {
            thereIsError = true;
        }
        else {
            if (angular.isObject(output)) {
                if (output.status.code != 0) {
                    thereIsError = true;
                }
            }
        }
        return thereIsError;
    }

    $scope.setDeviceName = function (name) {
        $scope.isBusyOnSettingDongle(true);
        var deviceName = (name === undefined ? $scope.deviceName : name);
        dongleService.setDeviceName(deviceName, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('setDeviceName', infoType, output)) {
                var errMsg = "Error in setting Device Name: " + name;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.showWaitAndReloadingDlg($scope.getDeviceInfo);
            }
        });
    }

    $scope.configNetwork = function () {
        var cfg = $scope.networkConfig;

        // var isValidIP = (/^([0-2]?[0-9]?[0-9]\.){3}[0-2]?[0-9]?[0-9]$/).test(cfg.IP);

        $scope.isBusyOnSettingDongle(true);
        dongleService.configNetwork(cfg.isStatic, cfg.IP, cfg.netMask, cfg.gateway, function (infoType, output) {
            $scope.appendLog(output);
            $scope.isBusyOnSettingDongle(false);

            if (infoType === 'error') {
                var errMsg = 'Error encountered when configuring network. Please check if your device IP changed';
                if (cfg.isStatic) {
                    errMsg += ' to ';
                    errMsg += cfg.IP;
                }
                if (angular.isDefined(output)) {
                    errMsg += '. ';
                    errMsg += output;
                }
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
            }
            else {
                // $scope.showWarning('Network configuration changed');
                $rootScope.$broadcast('warning', 'Network configuration changed');
            }
        });
    }

    $scope.setWirelessRadio = function (status) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setWirelessRadio(status, function (infoType, output) {
            $scope.wirelessRadioOn = status;

            if ($scope.errorCheckingInResponse('setWirelessRadio', infoType, output)) {
                var errMsg = "Error in setting wireless radio " + (status ? "on" : "off");
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.updateWirelessRadioInfo(status);
            }
        });
    }

    // first minute, every 3 seconds, then 10 seconds
    $scope.canUpdateWirelessInfo = function (index) {
        if (index <= 1) return true;

        if (index <= 60) {
            var rm = index % 3;
            return (rm === 0);
        }
        else {
            var rm2 = index % 10;
            return (rm2 === 0);
        }
    }

    $scope.updateCounter = 0;

    $scope.updateWirelessRadioInfo = function (status) {
        if (status) {    // turned on
            if ($scope.updateCounter > 0) {   // already running
                return;
            }
            if ($scope.updateCounter >= 99) {
                $scope.updateCounter = 0;
            }
            var timer1 = $interval(function () {
                $scope.updateCounter++;
                if ($scope.updateCounter === 1) {
                    $scope.isBusyOnSettingDongle(false);
                }
                if ($scope.canUpdateWirelessInfo($scope.updateCounter)) {
                    $scope.getWirelessInfo();
                    if ($scope.wirelessInfo.ssids_in_range.length > 0) {
                        $interval.cancel(timer1);
                        $scope.updateCounter = 0;
                    }
                }
            }
            , 1000, 99, true);
        }
        else {           // turned off
            var timer2 = $interval(function () {
                $interval.cancel(timer2);
                $scope.isBusyOnSettingDongle(false);
                $scope.getWirelessInfo();
            }
            , 1000, 1, true);
        }
    }

    $scope.connectToWireless = function (wireless) {
        $scope.wirelessConnection.passwordRequired = (wireless.password_required == 'yes');
        if ($scope.wirelessConnection.passwordRequired) {
            var foundItem = _.find($scope.wirelessInfo.cached_ssids, function (item) {
                return wireless.ssid === item.ssid;
            });
            if (foundItem === undefined) {
                $scope.connectToWirelessManually(wireless.ssid);
                return;
            }
        }

        $scope.isBusyOnSettingDongle(true);
        dongleService.connectToWireless(wireless.ssid, '', function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('connectToWireless', infoType, output)) {
                var errMsg = "Error in connecting to " + wireless.ssid;
                $scope.appendLog(errMsg);
                $scope.actionWhenCoonectionStillAvailable(
                    function () { $scope.connectToWirelessManually(wireless.ssid); },
                    function () {
                        // $scope.showError("Cannot connect to device. Please check if your device IP changed");
                        $rootScope.$broadcast('on-error', 'Cannot connect to device. Please check if your device IP changed');
                    }
                );
            }
            else {
                $scope.appendLog("Connecting to wireless: " + wireless.ssid + " submitted without password.");
            }
        });
    }

    $scope.cancelConnectToWireless = function () {
        var ssid = $scope.wirelessConnection.ssid;
        $scope.wirelessConnection.ssid = '';
        $scope.wirelessConnection.passwordRequired = false;
        $scope.wirelessConnection.password = '';
        $scope.isSettingDongle = false;
        $scope.appendLog("Connecting to wireless: " + ssid + " cancelled.");
    }

    $scope.connectToWirelessWithPassword = function () {
        var ssid = $scope.wirelessConnection.ssid;
        if (ssid === undefined) {
            $scope.appendLog("Connecting to wireless - invalid SSID: undefined");
            return;
        }
        ssid = ssid.replace(/(^"|"$)/g, '');
        if (ssid === '') {
            $scope.appendLog("Connecting to wireless - invalid SSID: empty");
            return;
        }
        var pswd = $scope.wirelessConnection.password;
        if (pswd === undefined) {
            pswd = '';
        }
        else {
            pswd = pswd.replace(/(^"|"$)/g, '');
        }

        $scope.isBusyOnSettingDongle(true);
        dongleService.connectToWireless(ssid, pswd, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);
            $scope.wirelessConnection.ssid = '';
            $scope.wirelessConnection.passwordRequired = false;
            $scope.wirelessConnection.password = '';
            $scope.isSettingDongle = false;

            if ($scope.errorCheckingInResponse('connectToWirelessWithPassword', infoType, output)) {
                var errMsg = "Error in connecting to " + ssid + ", please check if you entered correct ssid / password.";
                $scope.appendLog(errMsg);
                $scope.actionWhenCoonectionStillAvailable(
                    function () { $scope.connectToWirelessManually(ssid); },
                    function () {
                        // $scope.showError("Cannot connect to device. Please check if your device IP changed");
                        $rootScope.$broadcast('on-error', 'Cannot connect to device. Please check if your device IP changed');
                    }
                );
            }
            else {
                $scope.appendLog("Connecting to wireless: " + ssid + " submitted " + (pswd === '' ? "without " : "with ") + "password.");
            }
        });
    }

    $scope.connectToWirelessManually = function (ssid) {
        if (ssid === undefined) {
            $scope.wirelessConnection.ssid = '';
            $scope.wirelessConnection.manually = true;
        }
        else {
            $scope.wirelessConnection.ssid = ssid;
            $scope.wirelessConnection.manually = false;
        }

        $scope.wirelessConnection.showPassword = false;

        var args = {
            template: 'connectWirelessDlg',
            scope: $scope,
            showClose: false,
            closeByEscape: false,
            closeByDocument: false
        };
        ngDialog.open(args);
    }

    $scope.deleteWirelessInCache = function (ssid) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.deleteWirelessInCache(ssid, function (infoType, output) {
            $scope.appendLog(output);
            $scope.isBusyOnSettingDongle(false);

            $scope.updateWirelessRadioInfo(false);
        });
    }

    $scope.clearAllWirelessInCache = function () {
        $scope.isBusyOnSettingDongle(true);
        dongleService.clearAllWirelessInCache(function (infoType, output) {
            $scope.appendLog(output);
            $scope.isBusyOnSettingDongle(false);

            $scope.updateWirelessRadioInfo(false);
        });
    }

    $scope.setDlnaFeatures = function (status) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setDlnaFeatures(status, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            var onoff = (status ? "on" : "off");
            if ($scope.errorCheckingInResponse('setDlnaFeatures', infoType, output)) {
                var errMsg = "Error in setting DLNA features " + onoff;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.isDlnaFeaturesOn = status;
                $scope.appendLog("DLNA features set to " + onoff);
                $scope.showWaitAndReloadingDlg($scope.getDlnaFeatures);
            }
        });
    }

    $scope.setFileShare = function (status) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setFileShare(status, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            var onoff = (status ? "on" : "off");
            if ($scope.errorCheckingInResponse('setFileShare', infoType, output)) {
                var errMsg = "Error in setting File Share " + onoff;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.isFileShareOn = status;
                $scope.appendLog("File Share set to " + onoff);
                $scope.showWaitAndReloadingDlg($scope.getFileShare);
            }
        });
    }

    $scope.setDeleteOriginal = function (status) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setDeleteOriginal(status, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            var onoff = (status ? "on" : "off");
            if ($scope.errorCheckingInResponse('setDeleteOriginal', infoType, output)) {
                var errMsg = "Error in setting Delete Original feature " + onoff;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.isDeleteOriginalOn = status;
                $scope.appendLog("Delete Original feature to " + onoff);
                $scope.showWaitAndReloadingDlg($scope.getDeleteOriginal);
            }
        });
    }

    $scope.setUploadOriginal = function (status) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setUploadOriginal(status, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            var onoff = (status ? "on" : "off");
            if ($scope.errorCheckingInResponse('setUploadOriginal', infoType, output)) {
                var errMsg = "Error in setting Upload Original feature " + onoff;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.isUploadOriginalOn = status;
                $scope.appendLog("Upload Original feature to " + onoff);
                $scope.showWaitAndReloadingDlg($scope.getUploadOriginal);
            }
        });
    }

    $scope.setAutoNsUpdate = function (status) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setAutoNsUpdate(status, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            var onoff = (status ? "on" : "off");
            if ($scope.errorCheckingInResponse('setAutoNsUpdate', infoType, output)) {
                var errMsg = "Error in setting Auto Ns Update " + onoff;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.isAutoNsUpdateOn = status;
                $scope.appendLog("Auto Ns Update set to " + onoff);
                $scope.showWaitAndReloadingDlg($scope.getAutoNsUpdate);
            }
        });
    }

    $scope.formatDisk = function (id) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.formatDisk(id, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('formatDisk', infoType, output)) {
                var errMsg = "Error in formatting disk " + id;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.appendLog("Request to format disk " + id + " submitted.");
            }
        });
    }

    $scope.unmountDisk = function (id) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.unmountDisk(id, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('unmountDisk', infoType, output)) {
                var errMsg = "Error in unmounting disk " + id;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.appendLog("Request to unmount disk " + id + " submitted.");
                var timer2 = $interval(function () {
                    $scope.getExternalDiskInfo();
                    $interval.cancel(timer2);
                }
                , 1000, 1, true);
            }
        });
    }

    $scope.setDiskStorageType = function (id, storageType) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setDiskStorageType(id, storageType, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('setDiskStorageType', infoType, output)) {
                var errMsg = "Error in setting disk " + id + " to type " + storageType;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.appendLog("Request to set disk " + id + " to type " + storageType + " submitted.");
                var timer2 = $interval(function () {
                    $scope.getExternalDiskInfo();
                    $interval.cancel(timer2);
                }
                , 1000, 1, true);
            }
        });
    }

    $scope.resetToDefault = function (mode) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.resetToDefault(mode, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('resetToDefault', infoType, output)) {
                var errMsg = "Error in resetting to default.";
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.showWaitAndReloadingDlg(undefined, 60, $scope.getAllInfos);
            }
        });
    }

    $scope.sendLog = function () {
        $scope.isBusyOnSettingDongle(true);
        dongleService.sendLog(function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('sendLog', infoType, output)) {
                var errMsg = "Error in sending log.";
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
        });
    }

    $scope.getLog = function () {
        $scope.downloadingUrl = '';
        $scope.asyncApply();

        var url = dongleService.getLog();
        if(url !== undefined) {
            $scope.isBusyOnSettingDongle(true);
            $scope.downloadingUrl = $sce.trustAsResourceUrl(url);
            $scope.asyncApply();
            var timerDn = $interval(function () {
                $interval.cancel(timerDn);
                $scope.isBusyOnSettingDongle(false);
                $scope.downloadingUrl = '';
            }
            , 5000, 1, true);
        }
    }

    $scope.setJakartaUrl = function (url) {
        $scope.isBusyOnSettingDongle(true);
        var jkUrl = (url === undefined ? $scope.jakartaUrl : url);
        dongleService.setJakartaUrl(jkUrl, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('setJakartaUrl', infoType, output)) {
                var errMsg = "Error in sending Jakarta url: " + url;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                $scope.showWaitAndReloadingDlg($scope.getJakartaUrl);
            }
        });
    }

    $scope.setJakartaSecurity = function () {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setJakartaSecurity($scope.jakartaConfig.client_id,
                                         $scope.jakartaConfig.client_secret,
                                         $scope.authenticationInfo.username,
                                         $scope.jakartaConfig.password,
                                         $scope.jakartaConfig.user_agent,
                                         $scope.jakartaConfig.server_scope,
            function (infoType, output) {
                $scope.isBusyOnSettingDongle(false);

                if ($scope.errorCheckingInResponse('setJakartaSecurity', infoType, output)) {
                    var errMsg = "Error in sending Jakarta Security: " + url;
                    // $scope.showError(errMsg);
                    $rootScope.$broadcast('on-error', errMsg);
                    $scope.appendLog(errMsg);
                }
                else {
                    $scope.showWaitAndReloadingDlg($scope.getJakartaSecurityAndLastAuthenticationInfo);
                }
            });
    }

    $scope.setTranscodingParameters = function () {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setTranscodingParameters($scope.transcodingConfig.resolution_x,
                                         $scope.transcodingConfig.resolution_y,
                                         $scope.transcodingConfig.bitrate,
                                         $scope.transcodingConfig.framerate,
            function (infoType, output) {
                $scope.isBusyOnSettingDongle(false);

                if ($scope.errorCheckingInResponse('setTranscodingParameters', infoType, output)) {
                    var errMsg = "Error in sending Transcoding Parameters: " + url;
                    // $scope.showError(errMsg);
                    $rootScope.$broadcast('on-error', errMsg);
                    $scope.appendLog(errMsg);
                }
                else {
                    $scope.showWaitAndReloadingDlg($scope.getTranscodingParameters);
                }
            });
    }

    $scope.setStreamingParameters = function (resolution) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.setStreamingParameters(resolution, function (infoType, output) {
                $scope.isBusyOnSettingDongle(false);

                if ($scope.errorCheckingInResponse('setStreamingParameters', infoType, output)) {
                    var errMsg = "Error in sending Streaming Parameters: " + resolution;
                    // $scope.showError(errMsg);
                    $rootScope.$broadcast('on-error', errMsg);
                    $scope.appendLog(errMsg);
                }
                else {
                    $scope.showWaitAndReloadingDlg($scope.getStreamingParameters);
                }
            });
    }

    $scope.promptMessageText = '';
    $scope.promptReturningYes = undefined;

    $scope.promptDeletingContentItem = function (id) {
        $scope.selectedContentId = id;
        $scope.promptMessageText = 'Delete this item: ' + id + '?';
        $scope.promptReturningYes = function () {
            $scope.deleteContentItem($scope.selectedContentId);
        };

        var args = {
            template: 'promptActionDlg',
            scope: $scope,
            showClose: false,
            closeByEscape: true,
            closeByDocument: true
        };
        ngDialog.open(args);
    }

    $scope.deleteContentItem = function (id) {
        $scope.isBusyOnSettingDongle(true);
        dongleService.deleteContentItem(id, function (infoType, output) {
            $scope.isBusyOnSettingDongle(false);

            if ($scope.errorCheckingInResponse('deleteContentItem', infoType, output)) {
                var errMsg = "Error in deleting content item " + id + ": " + output;
                // $scope.showError(errMsg);
                $rootScope.$broadcast('on-error', errMsg);
                $scope.appendLog(errMsg);
            }
            else {
                try {
                    var current = angular.copy($scope.contents);
                    $scope.contents.content_items = _.filter(current.content_items, function (item) {
                        return item.gumi != id;
                    });
                }
                catch (error) {
                    $scope.appendLog("Error in deleteing content " + id);
                }
            }
        });
    }

    $scope.onSelectedFirmwareFile = function ($files) {
        if ($files.length < 1) {
            $scope.appendLog("No firmware file selected?");
            return;
        }

        $scope.firmwareFile = $files[0];
        $scope.firmwareFilePath = $files[0].name;
    }

    $scope.upgradeFirmwareByFile = function () {
        if ($scope.firmwareFile === undefined) {
            $scope.appendLog("Firmware file is not provided?");
            return;
        }

        /*
        if (isTesting) {
            $scope.isBusyOnSettingDongle(true);
            $scope.upgradePercentage = 0;
            var timer = $interval(function () {
                $scope.upgradePercentage += 5;
                if ($scope.upgradePercentage >= 99) {
                    $interval.cancel(timer);
                    $scope.upgradePercentage = 0;
                    $scope.appendLog("Firmware uploaded.");
                    $scope.isBusyOnSettingDongle(false);
                }
            }
            , 1000, 99, true);
            return;
        }
        // */

        $scope.isBusyOnSettingDongle(true);
        dongleService.uploadFirmwareFile($scope.firmwareFile, function (infoType, data) {
            if (infoType === 'progress') {
                $scope.upgradePercentage = data;
            }
            else {
                $scope.isBusyOnSettingDongle(false);
            }
        });
    }

    $scope.startChromecasting = function (content) {
        var foundItem = _.find($scope.contents.content_items, function (item) {
            return (content.gumi !== item.gumi && item.isChromecasting);
        });
        if (foundItem === undefined) {
            content.isChromecasting = true;
            $rootScope.$broadcast('start chromecast', content.gumi);
        }
    }

    $scope.nextContent = function () {

        var newStartIndex = $scope.contentStartIndex + $scope.contentWindowSize;

        if (newStartIndex < $scope.contents.content_items.length) {
            $scope.contentStartIndex = newStartIndex;
        }

    }

    $scope.previousContent = function () {

        var newStartIndex = $scope.contentStartIndex - $scope.contentWindowSize;

        if (newStartIndex < 0) {
            newStartIndex = 0;
        }

        $scope.contentStartIndex = newStartIndex;
    }
    
    
    $scope.castContentInSafari = function(content) {
        var url = 'http://' + location.host + ':8083/stream/vplaylist.m3u8?id=' + content.gumi + '&gumi=' + content.gumi;
        var html = '<html><body><video controls><source src = \"' + url + '\" type = \"video/mp4\"></video></body></html>';
        var myWindow = window.open("", "myWindow");
        myWindow.document.write(html);
    }
}
