import smbus
import time

def isDS3231Connected():
    # DS3231 I2C address
    DS3231_ADDRESS = 0x68
    
    # Create an SMBus instance
    bus = smbus.SMBus(1)  # Use 1 for Raspberry Pi

    try:
        # Attempt to read from the DS3231
        bus.read_byte(DS3231_ADDRESS)
        print("DS3231 is connected.")
        return True
    except IOError:
        print("DS3231 is not connected.")
        return False
    except Exception as e:
        print(f"An error occurred: {e}")
        return False

if __name__ == "__main__":
    # Example usage
    isDS3231Connected()
