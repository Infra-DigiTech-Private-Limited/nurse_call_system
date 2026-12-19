def getSerialNumber():
    serial = None # Default if serial number cannot be read
    try:
        with open("/proc/cpuinfo", "r") as file:
            for line in file:
                if line.startswith("Serial"):
                    serial = line.strip().split(": ")[1]
                    break
    except Exception as e:
        print(f"Error reading serial number: {e}")
    return serial

if __name__ == "__main__":
    serial_number = getSerialNumber()
    print(f"Raspberry Pi Serial Number: {serial_number}")
