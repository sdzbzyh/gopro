//////////////////////////////////////////////////////////////
// declare chromecast controller
//


'use strict';

function chromecastController($scope, $location, $http, $timeout, chromecastService) {
    $scope.castDeviceInfo = '';
    $scope.castStatusInfo = 'Idle';

    $scope.csatDeviceReady = false;
    $scope.isCasting = false;

    $scope.ownedContent = undefined;

    $scope.$on('start chromecast', function (event, gumi) {
        if ($scope.ownedContent === undefined) {
            return;
        }
        if ($scope.ownedContent.gumi === gumi) {
            $scope.startChromecast();
        }
    });

    $scope.asyncApply = function () {
        $timeout(function () { $scope.$apply() });
    }

    $scope.registerCallback = function () {
        chromecastService.subscribe(function (infoType, info) {
            if (infoType === 'message') {
                $scope.castStatusInfo = '# ' + info;
            }
            else if (infoType === 'receiver name') {
                $scope.castDeviceInfo = info;
                $scope.csatDeviceReady = true;
            }
            else if (infoType === 'media state') {
                $scope.castStatusInfo = info;
            }
            else if (infoType === 'media error') {
                $scope.castStatusInfo = '# Error: ' + info;
                $scope.isCasting = false;
            }
            else {
                return;
            }
            $scope.asyncApply();
        });
    }
	
    $scope.startChromecast = function () {
        $scope.registerCallback();

        if (!chromecastService.castExtensionFound()) {
            var errMsg = "Google Cast Extension not found.";
            $scope.castDeviceInfo = errMsg;
            $scope.showError(errMsg);
            $timeout(function () { $scope.ownedContent.isChromecasting = false }, 3000);
            return;
        }

        if (chromecastService.receiverFound) {
            $scope.castDeviceInfo = 'Choose your Chromecast device';
        }
        else {
            $scope.castDeviceInfo = 'NO Chromecast device found';
        }

	    chromecastService.startChromecast('');
	}

	$scope.stopChromecasting = function () {
	    chromecastService.stopChromecasting();
	    $scope.isCasting = false;
	    $scope.ownedContent.isChromecasting = false;
	}

	var IP = mediaServerIP;
	if (IP === '') {
	    IP = $location.$$host;
	}

	$scope.castContent = function () {

        var timestamp = new Date().getTime();
        var id = $scope.ownedContent.gumi + timestamp;
	
	    var url = $location.$$protocol + '://' + IP + ':8083/stream/vplaylist.m3u8?id=' + id + '&gumi=' + $scope.ownedContent.gumi;
	    var title = $scope.ownedContent.gumi;
	    chromecastService.startPlaying(url, title);
	    $scope.isCasting = true;

	    $scope.castStatusInfo = 'Buffering ...';
	    $scope.asyncApply();
	}
}
