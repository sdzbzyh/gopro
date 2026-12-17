/////////////////////////////////////////////////////////////
// init and general functions
//


'use strict';

// runs on document ready, by jQuery
$(function () {
    var vm = angular.element('#dongleContents').scope();
    vm.appendLog("Application started.");

    osDependentInit(vm.os, vm.browser, vm.device, vm.isChromeDesktop);
    loadData(vm, 500);
});

function osDependentInit(os, browser, device, isChromeDesktop) {
    if (os === 'windows') {
        $.getScript("lib/jquery.nicescroll.js", function (data, textStatus, jqxhr) {
            $("html").niceScroll();
        });
    }

    if (isChromeDesktop) {
        $.getScript("js/chromecast-sender.js", function (data, textStatus, jqxhr) {
            ;
        });
    }
}

function loadData(viewModel, timeout) {
    window.setTimeout(function () {
        viewModel.getAllInfos();
    }, timeout);
}

function jsonEscape(str)  {
    return str.replace(/\n/g, " ").replace(/\r/g, " ").replace(/\t/g, " ");
    // return str.replace(/\n/g, "\\\\n").replace(/\r/g, "\\\\r").replace(/\t/g, "\\\\t");
}

var mediaServerIP = '';
var logDownloadUrl = '';

