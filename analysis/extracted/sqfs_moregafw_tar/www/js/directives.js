//////////////////////////////////////////////////////////////
// Create application directives
//


'use strict';

// status-tab-content directive
function statusTabContent() {
    return {
        restrict: 'E',
        templateUrl: 'templates/status-tab-content.html'
    };
}

// admin-tab-content directive
function adminTabContent() {
    return {
        restrict: 'E',
        templateUrl: 'templates/admin-tab-content.html'
    };
}

// contents-tab-content directive
function contentsTabContent() {
    return {
        restrict: 'E',
        templateUrl: 'templates/content-management-tab-content.html'
    };
}

// support-tab-content directive
function supportTabContent() {
    return {
        restrict: 'E',
        templateUrl: 'templates/support-tab-content.html'
    };
}

// connect to wirelss manually dlg directive
function connectWirelessDlgContent() {
    return {
        restrict: 'E',
        templateUrl: 'templates/connect-wireless-template.html'
    };
}

// after action dlg directive
function afterActionDlgContent() {
    return {
        restrict: 'E',
        templateUrl: 'templates/after-action-dlg-template.html'
    };
}

// prompt action dlg directive
function promptActionDlgContent() {
    return {
        restrict: 'E',
        templateUrl: 'templates/prompt-action-dlg-template.html'
    };
}

// popup holder directive
function popupHolder(ngDialog) {
    return {
        restrict: 'E',
        template: '<div id="dialogHolder" style="width:0;height:0"></div>',
        scope: {},
        controller: function ($scope, $rootScope, ngDialog) {
            $scope.dlgId = '';

            $scope.errorInfo = '';
            $scope.showError = function (info) {
                $scope.errorInfo = info;
                var args = {
                    template: 'templates/error-dlg-template.html',
                    scope: $scope
                };
                ngDialog.open(args);
                $scope.dlgId = ngDialog.latestID;
            }

            $scope.$on('on-error', function (event, text) {
                $scope.showError(text);
            });

            $scope.warningInfo = '';
            $scope.showWarning = function (info) {
                $scope.warningInfo = info;
                var args = {
                    template: 'templates/warning-dlg-template.html',
                    scope: $scope
                };
                ngDialog.open(args);
                $scope.dlgId = ngDialog.latestID;
            }

            $scope.$on('warning', function (event, text) {
                $scope.showWarning(text);
            });

            $scope.textInfo = '';
            $scope.showTextInfo = function (info) {
                $scope.textInfo = info;
                var args = {
                    template: 'templates/textinfo-dlg-template.html',
                    scope: $scope
                };
                ngDialog.open(args);
                $scope.dlgId = ngDialog.latestID;
            }

            $scope.$on('show-text', function (event, text) {
                $scope.showTextInfo(text);
            });

            $scope.isLoaded = false;
            $scope.afterActionDlg = function (isLoaded, message) {
                $scope.isLoaded = isLoaded;
                if (message === '') {
                    return;
                }
                $scope.warningInfo = message;
                var args = {
                    template: 'templates/after-action-dlg-template.html',
                    scope: $scope,
                    showClose: false,
                    closeByEscape: false,
                    closeByDocument: false
                };
                ngDialog.open(args);
                $scope.dlgId = ngDialog.latestID;
            }

            $scope.$on('after-action', function (event, action) {
                $scope.afterActionDlg(action[0], action[1]);
            });
            $scope.$on('close-after-action', function (event) {
                ngDialog.close($scope.dlgId);
            });
        }
    };
}

