//////////////////////////////////////////////////////////////
// declare app module and root controller
//


'use strict';

// var appModule = createModule("GoPro");
createModule("GoPro");

// angular.bootstrap(document, ["GoPro"]);

function createModule(name) {
    var md = angular.module(name, ['ngRoute', 'angularFileUpload', 'ngResource', 'ng.deviceDetector', 'angularSpinner', 'ngDialog']);

    // register directives
    md.directive({
        "statusTabContent": statusTabContent,
        "adminTabContent": adminTabContent,
        "contentsTabContent": contentsTabContent,
        "supportTabContent": supportTabContent,
        "popupHolder": ['ngDialog', popupHolder],
        "connectWirelessDlgContent": connectWirelessDlgContent,
        "afterActionDlgContent": afterActionDlgContent,
        "promptActionDlgContent": promptActionDlgContent
    });

    // register filters
    md.filter({
        "default": defaultValueFilter,
        "trimQuotes": trimQuotesFilter,
        "trustAsResourceUrl": trustAsResourceUrlFilter,
        "limitContent": limitContent
    });

    // register factory
    md.factory({
        "dongleService": dongleService,
        "chromecastService": chromecastService
    });

    // register controllers
    md.controller({
        "RootController": rootController,
        "DongleController": dongleController,
        "ChromecastController": chromecastController
    });

    // md.value('selectedContent', {
    //     content: undefined
    // });

    md.config(['$httpProvider', function ($httpProvider) {
        // $httpProvider.defaults.useXDomain = true;
    }]);

    return md;
}

function rootController($scope, $filter, $rootScope, $timeout, deviceDetector, ngDialog) {
    $scope.os = deviceDetector.os;
    $scope.browser = deviceDetector.browser;
    $scope.device = deviceDetector.device;

    $scope.isChromeDesktop = (($scope.os === 'windows' || $scope.os === 'mac') && $scope.browser === 'chrome');
    
    $scope.isSafariDesktop = (($scope.os === 'mac') && $scope.browser === 'safari');

    $scope.log = "";
    $scope.showLog = false;

    $scope.asyncApply = function () {
        $timeout(function () { $scope.$apply() });
    }

    $scope.prependLog = function (message) {
        $scope.log = message + $scope.log;
        $scope.asyncApply();
    }

    $scope.appendLog = function (message) {
        var now = new Date();
        $scope.log += $filter('date')(now, 'y-M-d H:m');
        $scope.log += ': ';
        $scope.appendLogOnly(message);
    }

    $scope.appendLogOnly = function (message) {
        if(angular.isObject(message)) {
            $scope.log += angular.toJson(message);
        }
        else {
            $scope.log += message;
        }
        $scope.log += '\n';
        $scope.asyncApply();
    }

    $scope.onTabChanged = function (tabName) {
        $rootScope.$broadcast('tab changed', tabName);
    }

    /*
    $scope.$on('ngDialog.opened', function (e, $dialog) {
        console.log('ngDialog opened: ' + $dialog.attr('id'));
    });

    $scope.$on('ngDialog.closed', function (e, $dialog) {
        console.log('ngDialog closed: ' + $dialog.attr('id'));
    });
    // */
}
