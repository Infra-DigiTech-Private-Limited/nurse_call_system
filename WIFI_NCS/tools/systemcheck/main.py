import asyncio
from serial import getSerialNumber
from key import getKey
from verify import verifyActivationCode
from checkFirmware import checkFolders
from checkRTC import isDS3231Connected
from checkNetwork import isConnectedToWiFi

import time
import json
from fastapi import FastAPI, WebSocket, BackgroundTasks
from fastapi.staticfiles import StaticFiles
from fastapi.responses import FileResponse

app = FastAPI()

# Mount the static directory
app.mount("/static", StaticFiles(directory="static"), name="static")

# WebSocket connection variable
websocketInstance = None

# Serve index.html for root endpoint
@app.get("/")
async def readIndex():
    return FileResponse("static/index.html")

# WebSocket endpoint
@app.websocket("/ws")
async def websocketEndpoint(websocket: WebSocket):
    global websocketInstance
    websocketInstance = websocket
    await websocket.accept()
    
    while True:
        try:
            await websocket.receive_text()  # Keep connection open
        except Exception:
            break


# Background task function
async def checkSystem():
    print("check system function")
    serialNumber = getSerialNumber()  # Replace with actual serial number
    activationCode = getKey()  # Replace with actual activation code
    
    checks = [
        ("verifyActivationCode", lambda: verifyActivationCode(serialNumber, activationCode)),
        ("checkFolders", checkFolders),
        ("isDS3231Connected", isDS3231Connected),
        ("isConnectedToWiFi", isConnectedToWiFi),
    ]

    for name, check in checks:
        await asyncio.sleep(2)
        print("check:", name)
        result = check()
        message = json.dumps({"function": name, "success": result})

        if websocketInstance:
            await websocketInstance.send_text(message)
        
        if not result:
            break
        
          # Wait for 3 seconds before the next check
        await asyncio.sleep(2)

# Endpoint to trigger the system check
@app.get("/check_system")
async def checkSystemEndpoint(backgroundTasks: BackgroundTasks):
    backgroundTasks.add_task(checkSystem)
    return {"success": True}
