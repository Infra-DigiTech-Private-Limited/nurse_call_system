$(document).ready(function () {
    const ws = new WebSocket(`ws://${window.location.host}/ws`);

    ws.onopen = function () {
        console.log('WebSocket connection opened.');
    };

    ws.onmessage = function (event) {
        const data = JSON.parse(event.data);
        const { function: functionName, success } = data;
        console.log(data)

        const listItem = $(`#${functionName}`);
        const statusIcon = listItem.find('.statusIcon i');

        if (success) {
            listItem.addClass('success').removeClass('failed');
            statusIcon.removeClass('fa-clock').addClass('fa-check');
        } else {
            listItem.addClass('failed').removeClass('success');
            statusIcon.removeClass('fa-clock').addClass('fa-times');
        }
        if(functionName=="isConnectedToWiFi"&&success){
            setTimeout(function(){
                window.location.href = "http://localhost:8001";
            },3000)
        }
    };

    ws.onclose = function () {
        console.log('WebSocket connection closed.');
    };

    // Send a request after the page fully loads
    $.get("/check_system", function(response) {
        console.log("System check initiated", response);
    });
});
