//////////////////////////////////////////////////////////////
// declare chromecast factory
//


'use strict';

function chromecastService() {
    // constants
    var CAST_API_INITIALIZATION_DELAY = 1000;  // Cast initialization timer delay	
    var PROGRESS_BAR_UPDATE_DELAY = 1000;      // Progress bar update timer delay	
    var SESSION_IDLE_TIMEOUT = 300000;         // Session idle time out in miliseconds

	// global variables
	var currentMediaSession = null;
	var currentVolume = 0.8;
	var progressFlag = 1;
	var mediaCurrentTime = 0;
	var session = null;
	var storedSession = null;
	var timer = null;

	var foundExtension = false;
	if (chrome.cast) {
	    if (chrome.cast.extensionId !== undefined || chrome.cast.isAvailable) {
	        foundExtension = true;
	    }
	}

	// Call initialization
	if (foundExtension) {
	    setTimeout(initializeCastApi, CAST_API_INITIALIZATION_DELAY);
	}

	function runtimeMessage(message) {
	    if (callback !== null) {
	        callback('message', message);
	    }
	    else {
	        console.log(message);
	    }
	}
	
	// Initialization
	function initializeCastApi() {
	    // default app ID to the default media receiver app, you may change it to your own app ID/receiver
		var applicationIDs = [
			'BE6E4473', // hosted reference app
			chrome.cast.media.DEFAULT_MEDIA_RECEIVER_APP_ID
		];

		// auto join policy can be one of the following three
		// 1) no auto join
		// 2) same appID, same URL, same tab
		// 3) same appID and same origin URL
		var autoJoinPolicyArray = [
			chrome.cast.AutoJoinPolicy.PAGE_SCOPED,
			chrome.cast.AutoJoinPolicy.TAB_AND_ORIGIN_SCOPED,
			chrome.cast.AutoJoinPolicy.ORIGIN_SCOPED
		];

		// request session
		var sessionRequest = new chrome.cast.SessionRequest(applicationIDs[0]);
		var apiConfig = new chrome.cast.ApiConfig(sessionRequest,
			sessionListener, receiverListener, autoJoinPolicyArray[1]);

		chrome.cast.initialize(apiConfig, onInitSuccess, onError);
		runtimeMessage('Initializing CAST API ...');
	}
	
	// initialization success callback
	function onInitSuccess() {
	    runtimeMessage('Init success');

		// check if a session ID is saved into localStorage
		storedSession = JSON.parse(localStorage.getItem('storedSession'));
		if (storedSession) {
			var dateString = storedSession.timestamp;
			var now = new Date().getTime();
			if (now - dateString < SESSION_IDLE_TIMEOUT) {
			    runtimeMessage('join session by id, block');
			    // document.getElementById('joinsessionbyid').style.display = 'block';
			}
		}
	}

	// generic error callback
	// e: A chrome.cast.Error object.
	function onError(e) {
		runtimeMessage('Error: ' + e);
	}

	// generic success callback
	function onSuccess(message) {
		runtimeMessage(message);
	}

	// callback on success for stopping app
	function onStopAppSuccess() {
		runtimeMessage('Session stopped');
	}
		
	// session listener during initialization
	// e: session object
	function sessionListener(e) {
		runtimeMessage('New session ID:' + e.sessionId);

		session = e;
		// document.getElementById('casticon').src = CAST_ICON_THUMB_ACTIVE;
		if (session.media.length !== 0) {
		    runtimeMessage('Found ' + session.media.length + ' existing media sessions.');
			onMediaDiscovered('sessionListener', session.media[0]);
		}
		
		session.addMediaListener(onMediaDiscovered.bind(this, 'addMediaListener'));
		session.addUpdateListener(sessionUpdateListener.bind(this));

		// disable join by session id when auto join already
		if (storedSession) {
		    runtimeMessage('Stored session fount.');
			// document.getElementById('joinsessionbyid').style.display = 'none';
		}

		if (callback !== null) {
		    callback('receiver name', e.receiver.friendlyName);
		}
    }

	// session update listener
	function sessionUpdateListener(isAlive) {
		if (!isAlive) {
			session = null;
			// document.getElementById('casticon').src = CAST_ICON_THUMB_IDLE;
			
			// var playpauseresume = document.getElementById('playpauseresume');
			// playpauseresume.innerHTML = 'Play';
			if (timer) {
				clearInterval(timer);
			}
			else {
				timer = setInterval(updateCurrentTime.bind(this), PROGRESS_BAR_UPDATE_DELAY);
				// playpauseresume.innerHTML = 'Pause';
			}
		}
	}

	// receiver listener during initialization
	var _receiverFound = false;
	function receiverListener(e) {
	    if (e === 'available') {
	        _receiverFound = true;
			runtimeMessage('Receiver found');
		}
		else {
			runtimeMessage('Receiver list empty');
		}
	}
	
	// launch app and request session
	function launchApp() {
		runtimeMessage('launching app...');
		chrome.cast.requestSession(onRequestSessionSuccess, onLaunchError);
		if (timer) {
			clearInterval(timer);
		}
	}

	// callback on success for requestSession call
	// e: A non-null new session.
	function onRequestSessionSuccess(e) {
		runtimeMessage('session success: ' + e.sessionId);
		saveSessionID(e.sessionId);
		session = e;

	    // document.getElementById('casticon').src = CAST_ICON_THUMB_ACTIVE;
		session.addUpdateListener(sessionUpdateListener.bind(this));
		if (session.media.length !== 0) {
			onMediaDiscovered('onRequestSession', session.media[0]);
		}
		session.addMediaListener(onMediaDiscovered.bind(this, 'addMediaListener'));

		if (callback !== null) {
		    callback('receiver name', e.receiver.friendlyName);
		}
    }

	// callback on launch error
	function onLaunchError() {
		runtimeMessage('launch error');
	}

	// save session ID into localStorage for sharing
	// sessionId: A string for session ID
	function saveSessionID(sessionId) {
		if (typeof(Storage) != 'undefined') {
			// Store sessionId and timestamp into an object
			var object = {id: sessionId, timestamp: new Date().getTime()};
			localStorage.setItem('storedSession', JSON.stringify(object));
		}
	}

	// join session by a given session ID
	function joinSessionBySessionId() {
		if (storedSession) {
		    runtimeMessage('Found stored session id: ' + storedSession.id);
			chrome.cast.requestSessionById(storedSession.id);
		}
	}

	// stop app and session
	function stopApp() {
	    if (session === null) {
	        return;
	    }

		session.stop(onStopAppSuccess, onError);
		if (timer) {
			clearInterval(timer);
		}
	}

    // Updates the progress bar shown for each media item.
	function updateCurrentTime() {
	    if (!session || !currentMediaSession) {
	        return;
	    }

	    if (currentMediaSession.media && currentMediaSession.media.duration != null) {
	        var cTime = currentMediaSession.getEstimatedTime();
	        // document.getElementById('progress').value = parseInt(100 * cTime / currentMediaSession.media.duration);
	        // document.getElementById('progress_tick').innerHTML = cTime;
	    }
	    else {
	        // document.getElementById('progress').value = 0;
	        // document.getElementById('progress_tick').innerHTML = 0;
	        if (timer) {
	            clearInterval(timer);
	        }
	    }
	}

	// load media
	// mediaURL: media URL string
    // mediaTitle: media title string
	function loadMedia(mediaURL, mediaTitle) {
		if (!session) {
			runtimeMessage('no session?');
			return;
		}

		var mediaInfo;
		if (mediaURL) {
			mediaInfo = new chrome.cast.media.MediaInfo(mediaURL);
			// currentMediaThumb = 'images/video_icon.png';
		}
		else {
			runtimeMessage('loading...' + currentMediaURL);
			mediaInfo = new chrome.cast.media.MediaInfo(currentMediaURL);
		}

		mediaInfo.metadata = new chrome.cast.media.GenericMediaMetadata();
		mediaInfo.metadata.metadataType = chrome.cast.media.StreamType.LIVE; // chrome.cast.media.MetadataType.GENERIC;
		mediaInfo.contentType = 'application/x-mpegurl'; // 'video/mp4';

		mediaInfo.metadata.title = mediaTitle;
		mediaInfo.metadata.images = undefined; // [{'url': MEDIA_SOURCE_ROOT + currentMediaThumb}];

		var request = new chrome.cast.media.LoadRequest(mediaInfo);
		request.autoplay = true;
		request.currentTime = 0;

		session.loadMedia(request, onMediaDiscovered.bind(this, 'loadMedia'), onMediaError);
	}

	// callback on success for loading media
	// how: info string from callback
	// mediaSession: media session object
	function onMediaDiscovered(how, mediaSession) {
		runtimeMessage('new media session ID:' + mediaSession.mediaSessionId + ' (' + how + ')');
		currentMediaSession = mediaSession;
		currentMediaSession.addUpdateListener(onMediaStatusUpdate);
		mediaCurrentTime = currentMediaSession.currentTime;

		// playpauseresume.innerHTML = 'Play';
		// document.getElementById('playerstate').innerHTML = currentMediaSession.playerState;

		if (!timer) {
		    timer = setInterval(updateCurrentTime.bind(this), PROGRESS_BAR_UPDATE_DELAY);
			// playpauseresume.innerHTML = 'Pause';
		}
	}

	// callback on media loading error
	// e: A non-null media object
	function onMediaError(e) {
	    if (callback !== null) {
	        callback('media error', e.description);
	    }
	    else {
	        console.log('media error: ' + e.description);
	    }
	}
	
	// get media status initiated by sender when necessary
	function getMediaStatus() {
		if (!session || !currentMediaSession) {
			return;
		}

		currentMediaSession.getStatus(null, mediaCommandSuccessCallback.bind(this, 'got media status'), onError);
	}

	// callback for media status event
	function onMediaStatusUpdate(isAlive) {
		if (!isAlive) {
			// currentMediaTime = 0;
		}
		else {
		    if (callback !== null) {
		        callback('media state', currentMediaSession.playerState);
		    }
		    else {
		        console.log('media state: ' + currentMediaSession.playerState);
		    }

		    /*
            if (currentMediaSession.playerState == 'PLAYING') {
				if (progressFlag) {
					document.getElementById('progress').value = parseInt(100 *
						currentMediaSession.currentTime /
						currentMediaSession.media.duration);
					document.getElementById('progress_tick').innerHTML =
						currentMediaSession.currentTime;
					document.getElementById('duration').innerHTML =
						currentMediaSession.media.duration;
					progressFlag = 0;
				}
				document.getElementById('playpauseresume').innerHTML = 'Pause';
			}
            // */
		}
		// document.getElementById('playerstate').innerHTML = currentMediaSession.playerState;
	}

    // play media
	function playMedia() {
	    if (!currentMediaSession) {
	        return;
	    }

	    if (timer) {
	        clearInterval(timer);
	    }

	    currentMediaSession.play(null, mediaCommandSuccessCallback.bind(this, 'playing started for ' + currentMediaSession.sessionId), onError);
	    runtimeMessage('play started');
	    timer = setInterval(updateCurrentTime.bind(this), PROGRESS_BAR_UPDATE_DELAY);

        /*
	    var playpauseresume = document.getElementById('playpauseresume');
	    if (playpauseresume.innerHTML == 'Play') {
	        currentMediaSession.play(null,
              mediaCommandSuccessCallback.bind(this, 'playing started for ' +
                  currentMediaSession.sessionId),
              onError);
	        playpauseresume.innerHTML = 'Pause';
	        runtimeMessage('play started');
	        timer = setInterval(updateCurrentTime.bind(this),
                PROGRESS_BAR_UPDATE_DELAY);
	    }
	    else {
	        if (playpauseresume.innerHTML == 'Pause') {
	            currentMediaSession.pause(null,
                  mediaCommandSuccessCallback.bind(this, 'paused ' +
                      currentMediaSession.sessionId),
                  onError);
	            playpauseresume.innerHTML = 'Resume';
	            runtimeMessage('paused');
	        }
	        else {
	            if (playpauseresume.innerHTML == 'Resume') {
	                currentMediaSession.play(null,
                      mediaCommandSuccessCallback.bind(this, 'resumed ' +
                          currentMediaSession.sessionId),
                      onError);
	                playpauseresume.innerHTML = 'Pause';
	                runtimeMessage('resumed');
	                timer = setInterval(updateCurrentTime.bind(this),
                        PROGRESS_BAR_UPDATE_DELAY);
	            }
	        }
	    }
        // */
	}

    // stop media
	function stopMedia() {
	    if (!currentMediaSession) {
	        return;
	    }

	    currentMediaSession.stop(null, mediaCommandSuccessCallback.bind(this, 'stopped ' + currentMediaSession.sessionId), onError);

	    // var playpauseresume = document.getElementById('playpauseresume');
	    // playpauseresume.innerHTML = 'Play';
	    runtimeMessage('media stopped');
	    if (timer) {
	        clearInterval(timer);
	    }
	}

    // set media volume
    // level: A number for volume level
    // mute: A true/false for mute/unmute
	function setMediaVolume(level, mute) {
	    if (!currentMediaSession) {
	        return;
	    }

	    var volume = new chrome.cast.Volume();
	    volume.level = level;
	    currentVolume = volume.level;
	    volume.muted = mute;
	    var request = new chrome.cast.media.VolumeRequest();
	    request.volume = volume;
	    currentMediaSession.setVolume(request, mediaCommandSuccessCallback.bind(this, 'media set-volume done'), onError);
	}

    // set receiver volume
    // level: A number for volume level
    // mute: A true/false for mute/unmute
	function setReceiverVolume(level, mute) {
	    if (!session) {
	        return;
	    }

	    if (!mute) {
	        session.setReceiverVolumeLevel(level, mediaCommandSuccessCallback.bind(this, 'media set-volume done'), onError);
	        currentVolume = level;
	    }
	    else {
	        session.setReceiverMuted(true, mediaCommandSuccessCallback.bind(this, 'media set-volume done'), onError);
	    }
	}

    // mute media
    /*
	function muteMedia() {
	    if (!session || !currentMediaSession) {
	        return;
	    }

	    var muteunmute = document.getElementById('muteunmute');
	    // It's recommended that setReceiverVolumeLevel be used
	    // but media stream volume can be set instread as shown in the
	    // setMediaVolume(currentVolume, true);
	    if (muteunmute.innerHTML == 'Mute media') {
	        muteunmute.innerHTML = 'Unmute media';
	        setReceiverVolume(currentVolume, true);
	        runtimeMessage('media muted');
	    } else {
	        muteunmute.innerHTML = 'Mute media';
	        setReceiverVolume(currentVolume, false);
	        runtimeMessage('media unmuted');
	    }
	}
    // */

    // seek media position
    // pos: A number to indicate percent
	function seekMedia(pos) {
	    console.log('Seeking ' + currentMediaSession.sessionId + ':' + currentMediaSession.mediaSessionId + ' to ' + pos + '%');
	    progressFlag = 0;
	    var request = new chrome.cast.media.SeekRequest();
	    request.currentTime = pos * currentMediaSession.media.duration / 100;
	    currentMediaSession.seek(request, onSeekSuccess.bind(this, 'media seek done'), onError);
	}

    // callback on success for media commands
	function onSeekSuccess(info) {
	    runtimeMessage(info);
	    setTimeout(function () { progressFlag = 1 }, PROGRESS_BAR_UPDATE_DELAY);
	}

    // callback on success for media commands
	function mediaCommandSuccessCallback(info) {
	    runtimeMessage(info);
	}

		
    // var castSession = null;
	var callback = null;

	var factory = {
	    'subscribe': function (cb) {
	        callback = cb;
	    },
	    'castExtensionFound': function() {
	        return foundExtension;
	    },
	    'receiverFound': function() {
	        return _receiverFound;
	    },
	    'startChromecast': function (message) {
	        launchApp();

            /*
			if (castSession !== null) {
				castSession.sendMessage(MESSAGE_NAMESPACE, JSON.stringify(message), onSuccess, onError);
			} else {
				chrome.cast.requestSession(function (e) {
					castSession = e;
					castSession.sendMessage(MESSAGE_NAMESPACE, JSON.stringify(message), onSuccess, onError);
				});
			}
            // */
	    },
	    'stopChromecasting': function () {
	        stopMedia();
	        stopApp();
	    },
	    'startPlaying': function (url, title) {
	        loadMedia(url, title);
		}
	};

	return factory;	
}