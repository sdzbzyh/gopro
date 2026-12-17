//////////////////////////////////////////////////////////////
// declare app filters
//

function defaultValueFilter() {
    return function (value, defaultValue) {
        if (value === undefined || value === '') return defaultValue;
        else return value;
    }
}

function trimQuotesFilter() {
    return function (value) {
        if (value === undefined || value === '') return '';
        else return value.replace(/(^"|"$)/g, '');
    }
}

function trustAsResourceUrlFilter($sce) {
    return function(val) {
        return $sce.trustAsResourceUrl(val);
    };
}

// Filter to limit the number of items on the "Contents" tab per page
function limitContent () {
    return function(contentArray, startIndex, windowSize) {

        if (contentArray === undefined) {
            return contentArray;
        }

        var endIndex = startIndex + windowSize;

        //console.log ("startIndex = " + startIndex + " endIndex = " + endIndex);

        if (endIndex > contentArray.length) {
            endIndex = contentArray.length;
        }

        if (startIndex < 0) {
            startIndex = 0;
        }

        return contentArray.slice (startIndex, endIndex);
    };
}
