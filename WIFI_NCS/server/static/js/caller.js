$(document).ready(function () {
    const socket = io();


    const doctorId = 1;  // The doctor ID
    const appointmentList = $('#appointment-list');
    const walkinList = $('#walkin-list');

    // Function to fetch tokens from the API and update the UI
    function fetchTokens() {
        console.log("fetch tokens function")
        $.ajax({
            url: `/doctorTokens?id=${doctorId}`,
            method: 'GET',
            success: function (data) {
                updateLists(data);
            },
            error: function (error) {
                console.error('Error fetching tokens:', error);
            }
        });
    }

    // Function to update the token lists in the UI
    function updateLists(data) {
        // Clear existing lists
        appointmentList.empty();
        walkinList.empty();
        $("#appointmentNo").html("("+data.appointment_tokens.length+")")
        $("#walkinNo").html("("+data.walkin_tokens.length+")")
        // Populate upcoming tokens
        $.each(data.appointment_tokens.slice(0, 5), function (index, token) {
            appointmentList.append(`<li id=a${index}>Token: ${token.token}</li>`);
        });

        $.each(data.walkin_tokens.slice(0, 5), function (index, token) {
            walkinList.append(`<li id=id=w${index}>Token: ${token.token}</li>`);
        });
    }

    // Function to call the next token
    function callNextToken() {
        $.ajax({
            url: `/callNext?id=${doctorId}`,
            method: 'POST',
            success: function (response) {
                console.log('Next token called successfully');
                fetchTokens();
            },
            error: function (error) {
                console.error('Error calling next token:', error);
            }
        });
    }

    // Function to call the next token
    function callSelectedToken(token) {
        $.ajax({
            url: `/callSelect?id=${doctorId}&token=${token}`,
            method: 'POST',
            success: function (response) {
                console.log('Next token called successfully');
                fetchTokens();
            },
            error: function (error) {
                console.error('Error calling next token:', error);
            }
        });
    }

    // Delegated click handler for dynamically added 'li' elements
    $('#appointment-list, #walkin-list').on('click', 'li', function() {
        // Get the ID of the clicked list item
        const selectedTokenId = $(this).attr('id');
        const tokenText = $(this).text().substring(7); // Extract token after "Token: "
        console.log("Attempting to call: ", tokenText);
        callSelectedToken(tokenText);
        // Show the modal for selecting the visit type (add your modal logic here)

    });

    // Receive messages
    socket.on('tokenIssue', (msg) => {
        console.log("got socket message");
        console.log(msg);
        setTimeout(() => {
            fetchTokens();    
        },1000)
    });

    

    // Handle the Next button click
    $('#next-button').on('click', function () {
        callNextToken();
    });

    // Initial fetch of tokens when the page loads
    fetchTokens();
});
