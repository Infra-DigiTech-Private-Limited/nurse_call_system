import paho.mqtt.client as mqtt
import requests
import logging
import time

# Configure logging
logging.basicConfig(
    format='%(asctime)s - %(levelname)s - %(message)s',
    level=logging.INFO
)
logger = logging.getLogger(__name__)

# Constants
MQTT_BROKER = "localhost"
MQTT_PORT = 1883
BASE_URL = "http://localhost:8001"
RECONNECT_DELAY = 5  # seconds

def on_connect(client, userdata, flags, rc):
    if rc == 0:
        logger.info("Connected to MQTT broker")
        client.subscribe("call/#")
        client.subscribe("reset/#")
    else:
        logger.error(f"Connection failed with code {rc}")

def get_beds():
    """Fetch all beds from the server."""
    try:
        resp = requests.get(f"{BASE_URL}/beds")
        resp.raise_for_status()
        return resp.json()
    except Exception as e:
        print(f"❌ Failed to fetch beds: {e}")
        return []

def reset_device(device_id):
    """Send a reset request for one device."""
    try:
        resp = requests.put(f"{BASE_URL}/reset/{device_id}")
        if resp.status_code == 200:
            print(f"✅ Reset OK for device {device_id}")
        else:
            print(f"⚠️ Failed to reset {device_id}: {resp.status_code}")
    except Exception as e:
        print(f"❌ Error resetting {device_id}: {e}")

def reset_all():
    """Reset all active (non-zero status) devices."""
    beds = get_beds()
    if not beds:
        print("⚠️ No beds found.")
        return

    active = [b for b in beds if b.get("status", 0) != 0]
    if not active:
        print("✅ All beds are already idle.")
        return

    print(f"🔄 Found {len(active)} active beds. Sending reset commands...")
    for bed in active:
        device = bed.get("device")
        if device:
            reset_device(device)

    print("🏁 All active beds have been reset.")


def on_disconnect(client, userdata, rc):
    logger.warning(f"Disconnected from MQTT broker (rc: {rc})")
    reconnect(client)

def on_message(client, userdata, msg):
    topic = msg.topic
    payload = msg.payload.decode().lower()
    logger.info(f"Received message: {topic} = {payload}")

    try:
        # Extract device name (e.g., "dev12")
        device_name = topic.split('/')[-1]
        
        # Convert to device ID (01-12)
        if device_name.startswith("dev") and device_name[3:].isdigit():
            device_num = int(device_name[3:])
            if device_num==0:
                #reset section
                reset_all()
            if 1 <= device_num <= 32:  # Supports up to dev32
                device_id = f"{device_num:02d}"
                handle_device_message(topic, payload, device_id)
            else:
                logger.error(f"Invalid device number: {device_num}")
        else:
            logger.error(f"Invalid device format: {device_name}")
    except Exception as e:
        logger.error(f"Error processing message: {str(e)}")

def handle_device_message(topic, payload, device_id):
    endpoint = None
    
    if topic.startswith("call/"):
        if payload == "nurse":
            endpoint = f"call/{device_id}"
        elif payload == "emergency":
            endpoint = f"emergency/{device_id}"
        elif payload == "toilet":
            endpoint = f"extra1/{device_id}"
        elif payload == "house":
            endpoint = f"extra2/{device_id}"
        elif payload == "pantry":
            endpoint = f"extra3/{device_id}"
        else:
            logger.error(f"Invalid call payload: {payload}")
            return
    elif topic.startswith("reset/"):
        endpoint = f"reset/{device_id}"
    
    if endpoint:
        make_http_request(endpoint)

def make_http_request(endpoint):
    url = f"{BASE_URL}/{endpoint}"
    try:
        response = requests.put(url, timeout=5)
        if response.status_code == 200:
            logger.info(f"Success: {endpoint}")
        else:
            logger.error(f"HTTP error {response.status_code} for {endpoint}")
    except requests.exceptions.RequestException as e:
        logger.error(f"Request failed: {str(e)}")

def reconnect(client):
    while True:
        logger.info(f"Reconnecting in {RECONNECT_DELAY} seconds...")
        time.sleep(RECONNECT_DELAY)
        try:
            client.reconnect()
            return
        except Exception:
            logger.error("Reconnection failed. Retrying...")

def main():
    client = mqtt.Client()
    client.on_connect = on_connect
    client.on_disconnect = on_disconnect
    client.on_message = on_message

    while True:
        try:
            client.connect(MQTT_BROKER, MQTT_PORT, 60)
            client.loop_forever()
        except Exception as e:
            logger.error(f"Connection error: {str(e)}")
            time.sleep(RECONNECT_DELAY)

if __name__ == "__main__":
    main()