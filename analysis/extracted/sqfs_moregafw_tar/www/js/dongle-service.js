//////////////////////////////////////////////////////////////
// declare server factory
//


'use strict';

function dongleService($resource, $http, $window, $upload) {
    var factory = {
        'getInfoEx': function (url, cb) {
            var api = $resource(url, {}, { query: { method: 'GET', timeout: 60000, isArray: false } });
            return api.query(
                function (data) {
                    // var o = jsonEscape(data);
                    // var dataObj = eval('('+ o +')');
                    // cb('response', dataObj);
                    if (angular.isObject(data)) {
                        cb('response', data);
                    }
                    else {
                        cb('unknown', data);
                    }
                },
                function (error) {
                    var errMessage = '';
                    if (error.status !== undefined) {
                        errMessage += 'status = ';
                        errMessage += error.status;
                    }
                    else if (error.message !== undefined) {
                        errMessage += error.message;
                    }
                    console.log("# Error in " + url + " : " + errMessage);
                    cb('error', errMessage);
                }
            );
        },
        'getInfoExPost': function (url, cb) {
            var api = $resource(url, {}, { query: { method: 'POST', timeout: 60000, isArray: false } });
            return api.query(
                { }, // Post data goes here
                function (data) {
                    if (angular.isObject(data)) {
                        cb('response', data);
                    }
                    else {
                        cb('unknown', data);
                    }
                },
                function (error) {
                    var errMessage = '';
                    if (error.status !== undefined) {
                        errMessage += 'status = ';
                        errMessage += error.status;
                    }
                    else if (error.message !== undefined) {
                        errMessage += error.message;
                    }
                    console.log("# Error in " + url + " : " + errMessage);
                    cb('error', errMessage);
                }
            );
        },
        'getGeneralInfo': function (cb) {
            var url = 'admin/getGeneralInfo';
            this.getInfoEx(url, cb);
        },
        'getDeviceInfo': function (cb) {
            var url = 'admin/getDeviceName';
            this.getInfoEx(url, cb);
        },
        'getNetworkInfo': function (cb) {
            var url = 'admin/getNetworkInfo';
            this.getInfoEx(url, cb);
        },
        'getWirelessInfo': function (cb) {
            var url = 'admin/getWirelessInfo';
            this.getInfoEx(url, cb);
        },
        'getDlnaFeatures': function (cb) {
            var url = 'admin/getDlna';
            this.getInfoEx(url, cb);
        },
        'getFileShare': function (cb) {
            var url = 'admin/getFileShare';
            this.getInfoEx(url, cb);
        },
        'getDeleteOriginal': function (cb) {
            var url = 'admin/getDeleteOriginal';
            this.getInfoEx(url, cb);
        },
        'getUploadOriginal': function (cb) {
            var url = 'admin/getUploadOriginal';
            this.getInfoEx(url, cb);
        },
        'getDiskInfo': function (cb) {
            var url = 'admin/getDisksInfo';
            this.getInfoEx(url, cb);
        },
        'getExternalDiskInfo': function (cb) {
            var url = 'admin/getDisksInfoExt';
            this.getInfoEx(url, cb);
        },
        'getSmartInfo': function (id) {
            var url = 'admin/getSmartInfo?disk=' + id;
            return $http.get(url);  // return the promise of $http

            /*
            $http.get(url)
                .success(function (data, status, headers, config) {
                    cb('response', data);
                })
                .error(function (data, status, headers, config) {
                    cb('error', data);
                });
            // */

            // this.getInfoEx(url, cb);   // don't use $ressource for non-REST call
        },
        'getJakartaUrl': function (cb) {
            var url = 'admin/getJakartaUrl';
            this.getInfoEx(url, cb);
        },
        'getLastAuthenticationInfo': function (cb) {
            var url = 'admin/getLastAuthenticationInfo';
            this.getInfoEx(url, cb);
        },
        'getJakartaSecurity': function (cb) {
            var url = 'admin/temp_getJakartaSecurityCredentials';
            this.getInfoEx(url, cb);
        },
        'getAutoNsUpdate': function (cb) {
            var url = 'admin/getAutoNsUpdate';
            this.getInfoEx(url, cb);
        },
        'getTranscodingParameters': function (cb) {
            var url = 'admin/getTranscodingParameters';
            this.getInfoEx(url, cb);
        },
        'getStreamingParameters': function (cb) {
            var url = 'admin/getStreamingParameters';
            this.getInfoEx(url, cb);
        },
        'getContentItems': function (cb) {
            var url = 'admin/getContentItems';
            this.getInfoExPost(url, cb);
        },
        'pingServer': function () {
            return $http.get('admin/getGeneralInfo');
        },
        'controlActionEx': function (url, cb) {
            var api = $resource(url, {}, { query: { method: 'GET', timeout: 30000, isArray: false } });
            api.query(
                function (output) {
                    try {
                        if (output.status.code == '0') {
                            cb('response', url + ' : OK');
                        }
                        else {
                            cb('error', output.status.Message);
                        }
                    }
                    catch (ex) {
                        cb('error', ex.Message);
                    }
                },
                function (error) {
                    cb('error', error.Message);
                }
            );
        },
        'setDeviceName': function (name, cb) {
            var deviceName = escape(name);
            var url = 'admin/setDeviceName?name=' + deviceName;
            this.controlActionEx(url, cb);
        },
        'configNetwork': function (isStatic, IP, netMask, gateway, cb) {
            var url = 'admin/setNetwork?dhcp=' + (isStatic ? 'off' : 'on');
            if (isStatic) {
                url += '&ip=' + IP + '&netmask=' + netMask + '&gw=' + gateway;
            }
            this.controlActionEx(url, cb);
        },
        'setWirelessRadio': function (status, cb) {
            var onoff = (status ? 'on' : 'off');
            var url = 'admin/wirelessRadio?radio=' + onoff;
            this.controlActionEx(url, cb);
        },
        'connectToWireless': function (ssid, password, cb) {
            var url = 'admin/connect?ssid=' + escape(ssid);
            if (password !== '') {
                url += '&pwd=' + escape(password);
            }
            this.controlActionEx(url, cb);
        },
        'deleteWirelessInCache': function (ssid, cb) {
            var url = 'admin/deleteSSID?ssid=' + escape(ssid);
            this.controlActionEx(url, cb);
        },
        'clearAllWirelessInCache': function (cb) {
            var url = 'admin/deleteAllSSIDs';
            this.controlActionEx(url, cb);
        },
        'setDlnaFeatures': function (status, cb) {
            var onoff = (status ? 'on' : 'off');
            var url = 'admin/setDlna?feature=' + onoff;
            this.controlActionEx(url, cb);
        },
        'setFileShare': function (status, cb) {
            var onoff = (status ? 'on' : 'off');
            var url = 'admin/setFileShare?feature=' + onoff;
            this.controlActionEx(url, cb);
        },
        'setDeleteOriginal': function (status, cb) {
            var onoff = (status ? 'on' : 'off');
            var url = 'admin/setDeleteOriginal?feature=' + onoff;
            this.controlActionEx(url, cb);
        },
        'setUploadOriginal': function (status, cb) {
            var onoff = (status ? 'on' : 'off');
            var url = 'admin/setUploadOriginal?feature=' + onoff;
            this.controlActionEx(url, cb);
        },
        'setAutoNsUpdate': function (status, cb) {
            var onoff = (status ? 'on' : 'off');
            var url = 'admin/setAutoNsFwUpdate?feature=' + onoff;
            this.controlActionEx(url, cb);
        },
        'formatDisk': function (id, cb) {
            var url = 'admin/formatDisk?disk=' + id;
            this.controlActionEx(url, cb);
        },
        'unmountDisk': function (id, cb) {
            var url = 'admin/unmount?disk=' + id;
            this.controlActionEx(url, cb);
        },
        'setDiskStorageType': function (id, storageType, cb) {
            var url = 'admin/setDiskStorageType?disk=' + id + '&type=' + storageType;
            this.controlActionEx(url, cb);
        },
        'resetToDefault': function (mode, cb) {
            var url = 'admin/reset?mode=' + mode;
            this.controlActionEx(url, cb);
        },
        'sendLog': function (cb) {
            var url = 'admin/sendLog';
            this.controlActionEx(url, cb);
        },
        'getLog': function () {
            if ($window.logDownloadUrl === '') {
                return 'admin/getLog.tar';
            }
            else {
                return $window.logDownloadUrl;
            }
        },
        'setJakartaUrl': function (jkUrl, cb) {
            var url = 'admin/setJakartaUrl?url=' + jkUrl;
            this.controlActionEx(url, cb);
        },
        'setJakartaSecurity': function (client_id, client_secret, username, password, user_agent, server_scope, cb) {
            var query = 'client_id=' + escape(client_id) +
                        '&client_secret=' + escape(client_secret) +
                        '&username=' + escape(username) +
                        '&password=' + escape(password) +
                        '&user_agent=' + escape(user_agent) +
                        '&server_scope=' + escape(server_scope);

            var srcurl = 'admin/temp_setJakartaSecurityCredentials?' + query;
			var url = decodeURI(srcurl);
            this.controlActionEx(url, cb);
        },
        'setTranscodingParameters': function (resolution_x, resolution_y, bitrate, framerate, cb) {
            var query = 'resolution_x=' + escape(resolution_x) +
                        '&resolution_y=' + escape(resolution_y) +
                        '&bitrate=' + escape(bitrate) +
                        '&framerate=' + escape(framerate);

            var url = 'admin/setTranscodingParameters?' + query;
            this.controlActionEx(url, cb);
        },
        'setStreamingParameters': function (resolution_alias, cb) {
            var query = 'resolution=' + resolution_alias;

            var url = 'admin/setStreamingParameters?' + query;
            this.controlActionEx(url, cb);
        },
        'deleteContentItem': function (id, cb) {
            var url = 'admin/deleteContentItem?gumi=' + id;
            this.controlActionEx(url, cb);
        },
        'uploadFirmwareFile': function (firmwareFile, cb) {
            // see: https://github.com/danialfarid/angular-file-upload
            // and https://github.com/danialfarid/angular-file-upload/issues/88

            var fileReader = new FileReader();
            fileReader.readAsArrayBuffer(firmwareFile);
            fileReader.onload = function (e) {
                $upload.http({
                    url: 'update/',
                    method: 'PUT',
                    headers: { 'Content-Type': firmwareFile.type },
                    data: e.target.result
                }).progress(function (evt) {
                    cb('progress', parseInt(100.0 * evt.loaded / evt.total));
                }).success(function (data) {
                    cb('response', data);
                }).error(function (data) {
                    cb('error', data);
                });
            }

            // use .upload menber only for multi-files uploading
            /*
            var upload = $upload.upload({
                url: 'update/',
                method: 'PUT',
                // headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                transformRequest: angular.identity,
                // withCredentials: true,
                file: firmwareFile
                // set the file formData name ('Content-Desposition'). Default is 'file' 
                // fileFormDataName: myFile, //or a list of names for multiple files (html5).
                // customize how data is added to formData. See #40#issuecomment-28612000 for sample code 
                // formDataAppender: function(formData, key, val){}
            }).progress(function (evt) {
                cb('progress', parseInt(100.0 * evt.loaded / evt.total));
            }).success(function (data, status, headers, config) {
                // file is uploaded successfully
                cb('response', data);
            });
            // .error(...)
            // .then(success, error, progress); 
            // .xhr(function(xhr){xhr.upload.addEventListener(...)}) // access and attach any event listener to XMLHttpRequest.
            // */
        }
    };
    return factory;
}
